import 'dart:async';
import 'dart:collection';
import '../../core/zen_container.dart';
import '../../core/zen_logger.dart';
import '../../query/core/zen_storage.dart';
import '../../query/core/zen_query_cache.dart';
import 'zen_mutation_job.dart';

/// Handler function for replaying mutations
typedef ZenMutationHandler = Future<dynamic> Function(
    Map<String, dynamic> payload);

/// Predicate determining whether a replay error is transient/retryable.
///
/// Return `false` for permanent errors (e.g. 400/404/422 validation errors)
/// so the job moves immediately to the dead-letter queue instead of blocking
/// subsequent FIFO jobs.
typedef ZenMutationRetryPredicate = bool Function(Object error);

/// Callback invoked when a queued mutation exceeds `maxRetries` or fails with
/// a non-retryable error and is moved to the dead-letter queue.
typedef ZenMutationDeadLetterCallback = void Function(
    ZenMutationJob job, Object error);

/// Manages the offline mutation queue.
///
/// Stores offline mutations and replays them in strict FIFO order when the
/// network returns. Supports bounded retries and a persisted dead-letter queue
/// so permanent errors never deadlock subsequent jobs.
class ZenMutationQueue {
  /// Global mutation queue facade backed by [ZenContainer.global].
  static ZenMutationQueue get instance => ZenContainer.global.mutationQueue;

  final ZenQueryCache? _queryCache;

  ZenQueryCache get _cache => _queryCache ?? ZenContainer.global.queryCache;

  /// Creates a [ZenMutationQueue] bound to [queryCache] (defaults to [ZenContainer.global.queryCache]).
  ZenMutationQueue({ZenQueryCache? queryCache}) : _queryCache = queryCache;

  static const int defaultMaxRetries = 3;

  final Queue<ZenMutationJob> _queue = Queue<ZenMutationJob>();
  final List<ZenMutationJob> _deadLetterJobs = [];
  ZenStorage? _storage;
  bool _isProcessing = false;

  int _maxRetries = defaultMaxRetries;
  ZenMutationRetryPredicate? _shouldRetry;
  ZenMutationDeadLetterCallback? _onDeadLetter;

  /// Subscription to the network connectivity stream.
  StreamSubscription<bool>? _networkSubscription;

  /// Maximum replay attempts per job before moving to [deadLetterJobs].
  int get maxRetries => _maxRetries;

  /// Get the number of pending mutations in the queue
  int get pendingCount => _queue.length;

  /// Get a list of pending mutation jobs (for debugging/devtools)
  List<ZenMutationJob> get pendingJobs => _queue.toList();

  /// Number of permanently failed jobs currently in the dead-letter queue.
  int get deadLetterCount => _deadLetterJobs.length;

  /// Unmodifiable list of permanently failed jobs awaiting inspection or manual retry.
  List<ZenMutationJob> get deadLetterJobs => List.unmodifiable(_deadLetterJobs);

  /// Configure retry and dead-letter behavior for offline queue replay.
  void configure({
    int maxRetries = defaultMaxRetries,
    ZenMutationRetryPredicate? shouldRetry,
    ZenMutationDeadLetterCallback? onDeadLetter,
  }) {
    if (maxRetries < 1) {
      throw ArgumentError.value(maxRetries, 'maxRetries', 'must be >= 1');
    }
    _maxRetries = maxRetries;
    _shouldRetry = shouldRetry;
    _onDeadLetter = onDeadLetter;
  }

  /// Initialize the queue and restore from storage if available.
  ///
  /// If restored jobs exist, handlers are already registered, and the app is
  /// currently online, replay begins automatically.
  Future<void> init(ZenStorage? storage) async {
    _storage = storage;
    if (_storage != null) {
      await _restore();
      if (_queue.isNotEmpty && _registry.isNotEmpty && _cache.isOnline) {
        unawaited(process());
      }
    }
  }

  /// Clear all queued jobs, dead-letter jobs, handlers, configuration, storage,
  /// and network listener. Called automatically by `Zen.reset()`.
  void reset() {
    _networkSubscription?.cancel();
    _networkSubscription = null;
    _queue.clear();
    _deadLetterJobs.clear();
    _registry.clear();
    _storage = null;
    _isProcessing = false;
    _maxRetries = defaultMaxRetries;
    _shouldRetry = null;
    _onDeadLetter = null;
  }

  /// Set the network stream to listen for connectivity changes.
  void setNetworkStream(Stream<bool> stream) {
    _networkSubscription?.cancel();
    _networkSubscription = stream.listen((isOnline) {
      if (isOnline) {
        process();
      }
    });
  }

  /// Add a job to the queue
  void add(ZenMutationJob job) {
    _queue.add(job);
    _persist();
    ZenLogger.logDebug(
        'Mutation queued offline: ${job.mutationKey} (ID: ${job.id})');
  }

  /// Remove a job from the queue
  void remove(String id) {
    _queue.removeWhere((job) => job.id == id);
    _persist();
  }

  /// Move a dead-letter job back to the active queue with `retryCount: 0`
  /// and trigger replay immediately if online.
  void retryDeadLetter(String id) {
    final index = _deadLetterJobs.indexWhere((job) => job.id == id);
    if (index == -1) return;
    final job = _deadLetterJobs.removeAt(index).copyWith(retryCount: 0);
    _queue.add(job);
    _persist();
    if (_cache.isOnline) {
      unawaited(process());
    }
  }

  /// Remove all jobs from the dead-letter queue and persist.
  void clearDeadLetters() {
    _deadLetterJobs.clear();
    _persist();
  }

  /// Process the queue (replay mutations) in strict FIFO order.
  ///
  /// - If a job fails with a retryable error and has remaining retries
  ///   (`retryCount + 1 < maxRetries`), its retry count is persisted and
  ///   processing pauses to preserve strict FIFO ordering until the next pass.
  /// - If a job fails with a non-retryable error (`shouldRetry(e) == false`)
  ///   or reaches `maxRetries`, it moves to [deadLetterJobs], [onDeadLetter]
  ///   is invoked, and FIFO replay continues with subsequent jobs.
  Future<void> process() async {
    if (_isProcessing || _queue.isEmpty || !_cache.isOnline) {
      return;
    }

    _isProcessing = true;
    ZenLogger.logDebug(
        'Processing offline mutation queue (${_queue.length} jobs)...');

    try {
      while (_queue.isNotEmpty && _cache.isOnline) {
        final job = _queue.first;

        try {
          await _executeJob(job);
          remove(job.id);
        } catch (e) {
          ZenLogger.logError('Failed to replay mutation ${job.id}', e);

          // Guard against queue.remove() or queue.reset() during await
          if (_queue.isEmpty || _queue.first.id != job.id) {
            break;
          }

          final updated = job.copyWith(retryCount: job.retryCount + 1);
          final retryable = _shouldRetry?.call(e) ?? true;

          if (!retryable || updated.retryCount >= _maxRetries) {
            _queue.removeFirst();
            _deadLetterJobs.add(updated);
            _persist();
            try {
              _onDeadLetter?.call(updated, e);
            } catch (cbErr, cbStack) {
              ZenLogger.logError(
                  'Error in ZenMutationQueue onDeadLetter callback',
                  cbErr,
                  cbStack);
            }
            ZenLogger.logWarning(
                'Mutation ${updated.id} moved to dead-letter queue after ${updated.retryCount} attempt(s)');
            continue;
          }

          // Retryable failure with retries remaining: update head & pause pass
          // to preserve strict sequential ordering.
          _queue.removeFirst();
          _queue.addFirst(updated);
          _persist();
          break;
        }
      }
    } finally {
      _isProcessing = false;
    }
  }

  /// Map of mutation keys to handler functions
  final Map<String, ZenMutationHandler> _registry = {};

  /// Register mutation handlers required for replaying offline mutations.
  void registerHandlers(Map<String, ZenMutationHandler> handlers) {
    _registry.addAll(handlers);
  }

  // -- Internals --

  Future<void> _executeJob(ZenMutationJob job) async {
    final handler = _registry[job.mutationKey];
    if (handler == null) {
      ZenLogger.logWarning(
          'No handler registered for mutation key: ${job.mutationKey}. Dropping job.');
      return;
    }

    ZenLogger.logDebug('Replaying mutation: ${job.mutationKey}');
    await handler(job.payload);
  }

  Future<void> _persist() async {
    if (_storage == null) return;
    final jsonList = _queue.map((e) => e.toJson()).toList();
    final deadLetterList = _deadLetterJobs.map((e) => e.toJson()).toList();
    try {
      await _storage!.write('zen_mutation_queue', {
        'queue': jsonList,
        'deadLetter': deadLetterList,
      });
    } catch (e) {
      ZenLogger.logWarning('Failed to persist mutation queue: $e');
    }
  }

  Future<void> _restore() async {
    if (_storage == null) return;
    try {
      final data = await _storage!.read('zen_mutation_queue');
      if (data != null && data['queue'] is List) {
        final list = data['queue'] as List;
        _queue.clear();
        for (final item in list) {
          _queue.add(ZenMutationJob.fromJson(item));
        }
        ZenLogger.logDebug('Restored ${_queue.length} mutations from storage');
      }
      if (data != null && data['deadLetter'] is List) {
        final deadList = data['deadLetter'] as List;
        _deadLetterJobs.clear();
        for (final item in deadList) {
          _deadLetterJobs.add(ZenMutationJob.fromJson(item));
        }
      }
    } catch (e) {
      ZenLogger.logWarning('Failed to restore mutation queue: $e');
    }
  }
}
