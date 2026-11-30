import 'dart:async';
import 'dart:math';
import '../../controllers/zen_controller.dart';
import '../../reactive/reactive.dart';
import '../core/zen_query_enums.dart';

// Internal imports for offline support
import '../core/query_key.dart';
import '../core/zen_query_cache.dart';
import '../queue/zen_mutation_queue.dart';
import '../queue/zen_mutation_job.dart';
import '../../core/zen_logger.dart';

/// Internal snapshot for distinguishing absent cache entries from non-null values during rollback.
class _OptimisticSnapshot<T> {
  final bool hadPreviousValue;
  final T? previousValue;

  const _OptimisticSnapshot(this.hadPreviousValue, this.previousValue);
}

/// A reactive mutation that manages async data updates (creates/updates/deletes)
///
/// Example:
/// ```dart
/// final loginMutation = ZenMutation<User, LoginArgs>(
///   mutationFn: (args) => api.login(args),
///   onSuccess: (user, args) => print('Logged in as ${user.name}'),
///   onError: (error, args) => print('Login failed: $error'),
/// );
///
/// // Trigger
/// loginMutation.mutate(LoginArgs('user', 'pass'));
/// ```
class ZenMutation<TData, TVariables> extends ZenController {
  /// Unique key for this mutation.
  ///
  /// Required for offline support. If set, this mutation can be queued
  /// and replayed when the app comes back online.
  final String? mutationKey;

  /// Function that performs the mutation
  final Future<TData> Function(TVariables variables) mutationFn;

  /// Callback before mutation executes (useful for optimistic updates).
  /// Returns a context object that is passed to onError and onSettled.
  final FutureOr<Object?> Function(TVariables variables)? onMutate;

  /// Callback on success
  final void Function(TData data, TVariables variables, Object? context)?
      onSuccess;

  /// Callback on error
  final void Function(Object error, TVariables variables, Object? context)?
      onError;

  /// Callback when mutation is finished (success or error)
  /// Useful for invalidating queries
  final void Function(
    TData? data,
    Object? error,
    TVariables variables,
    Object? context,
  )? onSettled;

  /// Number of retry attempts (default 0 for mutations)
  final int retryCount;

  /// Base delay between retries
  final Duration retryDelay;

  /// Custom function to calculate retry delay
  final RetryDelayFn? retryDelayFn;

  /// Maximum delay for retries
  final Duration maxRetryDelay;

  /// Multiplier for exponential backoff
  final double retryBackoffMultiplier;

  /// Whether to use exponential backoff
  final bool exponentialBackoff;

  /// Whether to add random jitter to retry delays
  final bool retryWithJitter;

  /// Current status of the mutation
  final Rx<ZenMutationStatus> status = Rx(ZenMutationStatus.idle);

  /// Result data (null if not successful yet)
  final Rx<TData?> data = Rx(null);

  /// Current error (null if no error)
  final Rx<Object?> error = Rx(null);

  /// Whether the mutation is currently running
  RxBool get isLoading =>
      _isLoadingNotifier ??= RxBool(status.value == ZenMutationStatus.loading);
  RxBool? _isLoadingNotifier;

  /// Whether the mutation was successful
  bool get isSuccess => status.value == ZenMutationStatus.success;

  /// Whether the mutation failed
  bool get isError => status.value == ZenMutationStatus.error;

  /// Whether the mutation was queued offline awaiting replay
  bool get isQueued => status.value == ZenMutationStatus.queued;

  ZenMutation({
    required this.mutationFn,
    this.mutationKey,
    this.onMutate,
    this.onSuccess,
    this.onError,
    this.onSettled,
    this.retryCount = 0,
    this.retryDelay = const Duration(milliseconds: 200),
    this.retryDelayFn,
    this.maxRetryDelay = const Duration(seconds: 30),
    this.retryBackoffMultiplier = 2.0,
    this.exponentialBackoff = true,
    this.retryWithJitter = true,
  }) {
    // AUTOMATIC CHILD CONTROLLER TRACKING
    if (ZenController.currentParentController != null &&
        !ZenController.currentParentController!.isDisposed) {
      ZenController.currentParentController!.trackController(this);
    }
  }

  /// Number of currently running mutations globally.
  static final RxInt activeMutations = RxInt(0);

  /// Active mutations grouped by mutationKey (reactive per key).
  static final Map<String, RxInt> _activeByKey = {};

  static RxInt _counterForKey(String mutationKey) =>
      _activeByKey.putIfAbsent(mutationKey, () => RxInt(0));

  /// Returns true if ANY mutation is currently running.
  ///
  /// Reactive: You can use this inside a `ZenObserver` to show a global loading indicator.
  static bool get anyMutating => activeMutations.value > 0;

  /// Returns true if a mutation with the given [mutationKey] is currently running.
  ///
  /// Reactive: Reading this inside a `ZenObserver` or `computed()` automatically
  /// tracks only [mutationKey] and rebuilds when mutations for that key start or finish.
  static bool isMutatingKey(String mutationKey) =>
      _counterForKey(mutationKey).value > 0;

  /// Returns the number of currently running mutations with the given [mutationKey].
  ///
  /// Reactive: Reading this inside a `ZenObserver` or `computed()` tracks [mutationKey].
  static int activeMutationsForKey(String mutationKey) =>
      _counterForKey(mutationKey).value;

  /// Reset all active mutation counters (primarily for testing and full reset).
  static void resetActiveCounters() {
    activeMutations.value = 0;
    for (final counter in _activeByKey.values) {
      counter.value = 0;
      counter.dispose();
    }
    _activeByKey.clear();
  }

  /// Execute the mutation.
  ///
  /// You can provide call-time callbacks [onSuccess], [onError], and [onSettled]
  /// which will run *after* the mutation-level callbacks defined in the constructor.
  Future<TData?> mutate(
    TVariables variables, {
    void Function(TData data, TVariables variables)? onSuccess,
    void Function(Object error, TVariables variables)? onError,
    void Function(TData? data, Object? error, TVariables variables)? onSettled,
  }) async {
    if (isDisposed) {
      throw StateError('Mutation has been disposed');
    }
    // Clear any pending reset request from a prior call to reset() so this
    // fresh mutate() runs to completion rather than exiting immediately.
    _resetRequested = false;

    // Reset state
    status.value = ZenMutationStatus.loading;
    _isLoadingNotifier?.value = true;
    error.value = null;
    update();

    activeMutations.value++;
    if (mutationKey != null) {
      final keyCounter = _counterForKey(mutationKey!);
      keyCounter.value++;
    }
    Object? context;

    try {
      // 1. Lifecycle: onMutate
      // Run immediately (optimistic updates depend on this)
      if (onMutate != null) {
        context = await onMutate!(variables);
      }

      // 2. Check Offline / Queueing
      if (mutationKey != null && !ZenQueryCache.instance.isOnline) {
        return await _queueOfflineMutation(variables);
      }

      int retryAttempt = 0;
      late TData result;

      while (true) {
        try {
          result = await mutationFn(variables);
          break;
        } catch (e) {
          if (isDisposed) rethrow;

          // If we went offline mid-execution and this mutation is keyed,
          // bubble out so the outer catch can queue it.
          if (mutationKey != null && !ZenQueryCache.instance.isOnline) {
            rethrow;
          }

          if (retryAttempt >= retryCount) rethrow;

          retryAttempt++;
          final keyStr = mutationKey ?? 'unnamed';
          ZenLogger.logDebug(
              'Mutation $keyStr failed, retrying ($retryAttempt/$retryCount)');
          await _cancellableDelay(_calculateRetryDelay(retryAttempt, e));
          if (isDisposed) rethrow;
          // reset() was called during the backoff window — exit the retry loop
          // cleanly without rethrowing. The mutation remains usable.
          if (_resetRequested) return null;
        }
      }

      if (isDisposed) return null;

      // Update state: Success
      data.value = result;
      status.value = ZenMutationStatus.success;
      _isLoadingNotifier?.value = false;
      update();

      // Lifecycle callbacks...
      this.onSuccess?.call(result, variables, context);
      onSuccess?.call(result, variables);

      this.onSettled?.call(result, null, variables, context);
      onSettled?.call(result, null, variables);

      return result;
    } catch (e) {
      if (isDisposed) return null;

      // Check if we should queue due to network error during execution
      // (Simple check for now, can be improved to check Exception type)
      if (mutationKey != null && !ZenQueryCache.instance.isOnline) {
        return await _queueOfflineMutation(variables); // coverage:ignore-line
      }

      // Update state: Error
      error.value = e;
      status.value = ZenMutationStatus.error;
      _isLoadingNotifier?.value = false;
      update();

      // Lifecycle callbacks...
      this.onError?.call(e, variables, context);
      onError?.call(e, variables); // coverage:ignore-line

      this.onSettled?.call(null, e, variables, context);
      onSettled?.call(null, e, variables); // coverage:ignore-line

      return null;
    } finally {
      activeMutations.value--;
      if (mutationKey != null) {
        final keyCounter = _activeByKey[mutationKey!];
        if (keyCounter != null && !keyCounter.isDisposed) {
          final next = keyCounter.value - 1;
          keyCounter.value = next > 0 ? next : 0;
        }
      }
    }
  }

  /// Timer and completer for genuinely cancelling in-flight retry delay timers
  Timer? _retryTimer;
  Completer<void>? _retryCancelCompleter;

  /// Set to true by [reset] to signal that the retry loop should exit cleanly.
  /// Cleared at the top of [mutate] so the mutation remains reusable after reset.
  bool _resetRequested = false;

  Future<void> _cancellableDelay(Duration delay) {
    _cancelRetryTimer();
    final completer = Completer<void>();
    _retryCancelCompleter = completer;
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      if (!completer.isCompleted) {
        completer.complete();
      }
    });
    return completer.future;
  }

  void _cancelRetryTimer() {
    _retryTimer?.cancel();
    _retryTimer = null;
    if (_retryCancelCompleter != null && !_retryCancelCompleter!.isCompleted) {
      _retryCancelCompleter!.complete();
    }
    _retryCancelCompleter = null;
  }

  Future<TData?> _queueOfflineMutation(TVariables variables) async {
    // Attempt to serialize variables
    Map<String, dynamic> payload;
    try {
      if (variables is Map<String, dynamic>) {
        payload = variables;
      } else {
        // Try dynamic dispatch to toJson
        payload = (variables as dynamic).toJson(); // coverage:ignore-line
      }
    } catch (_) {
      throw StateError(// coverage:ignore-line
          'Cannot queue offline mutation: variables must be Map<String, dynamic> or have toJson()');
    }

    final job = ZenMutationJob(
      id: '${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(10000)}',
      mutationKey: mutationKey!,
      action: ZenMutationAction.custom,
      payload: payload,
      createdAt: DateTime.now(),
    );

    ZenMutationQueue.instance.add(job);

    // Queued offline is not an error state — clear loading and error cleanly
    error.value = null;
    _isLoadingNotifier?.value = false;
    status.value = ZenMutationStatus.queued;
    update();

    return null;
  }

  /// Reset the mutation state to idle.
  ///
  /// If called while a [mutate] call is in-flight (e.g. waiting in a retry
  /// backoff window), the retry loop exits cleanly and the [mutate] future
  /// resolves with `null`. The mutation remains fully usable afterward.
  void reset() {
    _resetRequested = true;
    _cancelRetryTimer();
    data.value = null;
    error.value = null;
    status.value = ZenMutationStatus.idle;
    _isLoadingNotifier?.value = false;
    update();
  }

  @override
  void onClose() {
    _cancelRetryTimer();
    status.dispose();
    data.dispose();
    error.dispose();
    _isLoadingNotifier?.dispose();
    super.onClose();
  }

  /// Calculate retry delay with exponential backoff and optional jitter.
  /// [attempt] is 1-indexed (1 = first retry).
  /// [currentError] is the error that caused this retry — always non-null
  /// at call sites.
  Duration _calculateRetryDelay(int attempt, Object currentError) {
    if (retryDelayFn != null) {
      final delay = retryDelayFn!(attempt - 1, currentError);
      ZenLogger.logDebug(
        'Retry delay for attempt $attempt: ${delay.inMilliseconds}ms (custom function)',
      );
      return delay;
    }

    if (!exponentialBackoff) {
      return retryDelay;
    }

    final baseMs = retryDelay.inMilliseconds;
    final exponentialMs = baseMs * pow(retryBackoffMultiplier, attempt - 1);
    final cappedMs =
        min(exponentialMs, maxRetryDelay.inMilliseconds.toDouble());

    var finalMs = cappedMs;
    if (retryWithJitter) {
      final jitterRange = cappedMs * 0.2;
      final jitter = jitterRange * (Random().nextDouble() - 0.5) * 2;
      finalMs = cappedMs + jitter;
    }

    final delay = Duration(milliseconds: finalMs.toInt());
    ZenLogger.logDebug(
      'Retry delay for attempt $attempt: ${delay.inMilliseconds}ms '
      '(exponential: $exponentialBackoff, jitter: $retryWithJitter)',
    );
    return delay;
  }

  // =========================================================================
  // STATIC HELPER FACTORIES
  // =========================================================================

  /// Create a mutation that optimistically adds an item to a list.
  ///
  /// Automatically:
  /// - Adds item to list immediately (optimistic update)
  /// - Rolls back on error
  /// - Supports offline queueing
  ///
  /// Example:
  /// ```dart
  /// final createPost = ZenMutation.listPut<Post>(
  ///   queryKey: 'posts',
  ///   mutationFn: (post) => api.createPost(post),
  /// );
  /// ```
  static ZenMutation<TData, TData> listPut<TData>({
    required Object queryKey,
    String? mutationKey,
    required Future<TData> Function(TData item) mutationFn,
    bool addToStart = true,
    void Function(TData data, TData item, Object? context)? onSuccess,
    void Function(Object error, TData item)? onError,
  }) {
    final normalizedKey = QueryKey.normalize(queryKey);
    return ZenMutation<TData, TData>(
      mutationKey: mutationKey ?? '${normalizedKey}_listPut',
      mutationFn: mutationFn,
      onMutate: (item) async {
        final hadPrevious = ZenQueryCache.instance.hasCachedData(queryKey);
        final oldList =
            ZenQueryCache.instance.getCachedData<List<TData>>(queryKey);
        ZenQueryCache.instance.setQueryData<List<TData>>(
          queryKey,
          (old) {
            final list = old ?? <TData>[];
            return addToStart ? [item, ...list] : [...list, item];
          },
        );
        return _OptimisticSnapshot<List<TData>>(hadPrevious, oldList);
      },
      onSuccess: (data, item, context) {
        final prev = context is _OptimisticSnapshot<List<TData>>
            ? context.previousValue
            : context;
        onSuccess?.call(data, item, prev);
      },
      onError: (err, item, context) {
        if (context is _OptimisticSnapshot<List<TData>>) {
          if (context.hadPreviousValue && context.previousValue != null) {
            ZenQueryCache.instance.setQueryData<List<TData>>(
              queryKey,
              (_) => context.previousValue!,
            );
          } else {
            ZenQueryCache.instance.clearCacheEntry(queryKey);
          }
        }
        onError?.call(err, item);
      },
    );
  }

  /// Create a mutation that optimistically updates an item in a list.
  ///
  /// Automatically:
  /// - Updates item in list immediately (optimistic update)
  /// - Rolls back on error
  /// - Supports offline queueing
  ///
  /// Example:
  /// ```dart
  /// final updatePost = ZenMutation.listSet<Post>(
  ///   queryKey: 'posts',
  ///   mutationFn: (post) => api.updatePost(post),
  ///   where: (item, updated) => item.id == updated.id,
  /// );
  /// ```
  static ZenMutation<TData, TData> listSet<TData>({
    required Object queryKey,
    String? mutationKey,
    required Future<TData> Function(TData item) mutationFn,
    required bool Function(TData item, TData updated) where,
    void Function(TData data, TData item, Object? context)? onSuccess,
    void Function(Object error, TData item)? onError,
  }) {
    final normalizedKey = QueryKey.normalize(queryKey);
    return ZenMutation<TData, TData>(
      mutationKey: mutationKey ?? '${normalizedKey}_listSet',
      mutationFn: mutationFn,
      onMutate: (item) async {
        final hadPrevious = ZenQueryCache.instance.hasCachedData(queryKey);
        final oldList =
            ZenQueryCache.instance.getCachedData<List<TData>>(queryKey);
        ZenQueryCache.instance.setQueryData<List<TData>>(
          queryKey,
          (old) => old?.map((i) => where(i, item) ? item : i).toList() ?? [],
        );
        return _OptimisticSnapshot<List<TData>>(hadPrevious, oldList);
      },
      onSuccess: (data, item, context) {
        final prev = context is _OptimisticSnapshot<List<TData>>
            ? context.previousValue
            : context;
        onSuccess?.call(data, item, prev);
      },
      onError: (err, item, context) {
        if (context is _OptimisticSnapshot<List<TData>>) {
          if (context.hadPreviousValue && context.previousValue != null) {
            ZenQueryCache.instance.setQueryData<List<TData>>(
              queryKey,
              (_) => context.previousValue!,
            );
          } else {
            ZenQueryCache.instance.clearCacheEntry(queryKey);
          }
        }
        onError?.call(err, item);
      },
    );
  }

  /// Create a mutation that optimistically removes an item from a list.
  ///
  /// Automatically:
  /// - Removes item from list immediately (optimistic update)
  /// - Rolls back on error
  /// - Supports offline queueing
  ///
  /// Example:
  /// ```dart
  /// final deletePost = ZenMutation.listRemove<Post>(
  ///   queryKey: 'posts',
  ///   mutationFn: (post) => api.deletePost(post.id),
  ///   where: (item, toRemove) => item.id == toRemove.id,
  /// );
  /// ```
  static ZenMutation<void, TData> listRemove<TData>({
    required Object queryKey,
    String? mutationKey,
    required Future<void> Function(TData item) mutationFn,
    required bool Function(TData item, TData toRemove) where,
    void Function(TData item, Object? context)? onSuccess,
    void Function(Object error, TData item)? onError,
  }) {
    final normalizedKey = QueryKey.normalize(queryKey);
    return ZenMutation<void, TData>(
      mutationKey: mutationKey ?? '${normalizedKey}_listRemove',
      mutationFn: mutationFn,
      onMutate: (item) async {
        final hadPrevious = ZenQueryCache.instance.hasCachedData(queryKey);
        final oldList =
            ZenQueryCache.instance.getCachedData<List<TData>>(queryKey);
        ZenQueryCache.instance.setQueryData<List<TData>>(
          queryKey,
          (old) => old?.where((i) => !where(i, item)).toList() ?? [],
        );
        return _OptimisticSnapshot<List<TData>>(hadPrevious, oldList);
      },
      onSuccess: (_, item, context) {
        final prev = context is _OptimisticSnapshot<List<TData>>
            ? context.previousValue
            : context;
        onSuccess?.call(item, prev);
      },
      onError: (err, item, context) {
        if (context is _OptimisticSnapshot<List<TData>>) {
          if (context.hadPreviousValue && context.previousValue != null) {
            ZenQueryCache.instance.setQueryData<List<TData>>(
              queryKey,
              (_) => context.previousValue!,
            );
          } else {
            ZenQueryCache.instance.clearCacheEntry(queryKey);
          }
        }
        onError?.call(err, item);
      },
    );
  }

  /// Create a mutation that optimistically creates/adds a single value.
  ///
  /// Automatically:
  /// - Sets value immediately (optimistic update)
  /// - Rolls back on error
  /// - Supports offline queueing
  ///
  /// Example:
  /// ```dart
  /// final createUser = ZenMutation.put<User>(
  ///   queryKey: 'current_user',
  ///   mutationFn: (user) => api.createUser(user),
  /// );
  /// ```
  static ZenMutation<TData, TData> put<TData>({
    required Object queryKey,
    String? mutationKey,
    required Future<TData> Function(TData value) mutationFn,
    void Function(TData data, TData value, Object? context)? onSuccess,
    void Function(Object error, TData value)? onError,
  }) {
    final normalizedKey = QueryKey.normalize(queryKey);
    return ZenMutation<TData, TData>(
      mutationKey: mutationKey ?? '${normalizedKey}_put',
      mutationFn: mutationFn,
      onMutate: (value) async {
        final hadPrevious = ZenQueryCache.instance.hasCachedData(queryKey);
        final oldValue = ZenQueryCache.instance.getCachedData<TData>(queryKey);
        ZenQueryCache.instance.setQueryData<TData>(
          queryKey,
          (_) => value,
        );
        return _OptimisticSnapshot<TData>(hadPrevious, oldValue);
      },
      onSuccess: (data, value, context) {
        final prev = context is _OptimisticSnapshot<TData>
            ? context.previousValue
            : context;
        onSuccess?.call(data, value, prev);
      },
      onError: (err, value, context) {
        if (context is _OptimisticSnapshot<TData>) {
          if (context.hadPreviousValue && context.previousValue != null) {
            ZenQueryCache.instance.setQueryData<TData>(
              queryKey,
              (_) => context.previousValue as TData,
            );
          } else {
            ZenQueryCache.instance.clearCacheEntry(queryKey);
          }
        }
        onError?.call(err, value);
      },
    );
  }

  /// Create a mutation that optimistically updates a single value.
  ///
  /// Automatically:
  /// - Updates value immediately (optimistic update)
  /// - Rolls back on error
  /// - Supports offline queueing
  ///
  /// Example:
  /// ```dart
  /// final updateUser = ZenMutation.set<User>(
  ///   queryKey: 'current_user',
  ///   mutationFn: (user) => api.updateUser(user),
  /// );
  /// ```
  static ZenMutation<TData, TData> set<TData>({
    required Object queryKey,
    String? mutationKey,
    required Future<TData> Function(TData value) mutationFn,
    void Function(TData data, TData value, Object? context)? onSuccess,
    void Function(Object error, TData value)? onError,
  }) {
    final normalizedKey = QueryKey.normalize(queryKey);
    return ZenMutation<TData, TData>(
      mutationKey: mutationKey ?? '${normalizedKey}_set',
      mutationFn: mutationFn,
      onMutate: (value) async {
        final hadPrevious = ZenQueryCache.instance.hasCachedData(queryKey);
        final oldValue = ZenQueryCache.instance.getCachedData<TData>(queryKey);
        ZenQueryCache.instance.setQueryData<TData>(
          queryKey,
          (_) => value,
        );
        return _OptimisticSnapshot<TData>(hadPrevious, oldValue);
      },
      onSuccess: (data, value, context) {
        final prev = context is _OptimisticSnapshot<TData>
            ? context.previousValue
            : context;
        onSuccess?.call(data, value, prev);
      },
      onError: (err, value, context) {
        if (context is _OptimisticSnapshot<TData>) {
          if (context.hadPreviousValue && context.previousValue != null) {
            ZenQueryCache.instance.setQueryData<TData>(
              queryKey,
              (_) => context.previousValue as TData,
            );
          } else {
            ZenQueryCache.instance.clearCacheEntry(queryKey);
          }
        }
        onError?.call(err, value);
      },
    );
  }

  /// Create a mutation that optimistically removes/deletes a single value.
  ///
  /// Automatically:
  /// - Clears cached value immediately while keeping any active [ZenQuery] registered
  /// - Rolls back on error
  /// - Supports offline queueing
  ///
  /// Example:
  /// ```dart
  /// final logout = ZenMutation.remove(
  ///   queryKey: 'current_user',
  ///   mutationFn: () => api.logout(),
  /// );
  /// ```
  static ZenMutation<void, void> remove({
    required Object queryKey,
    String? mutationKey,
    required Future<void> Function() mutationFn,
    void Function(Object? context)? onSuccess,
    void Function(Object error)? onError,
  }) {
    final normalizedKey = QueryKey.normalize(queryKey);
    return ZenMutation<void, void>(
      mutationKey: mutationKey ?? '${normalizedKey}_remove',
      mutationFn: (_) => mutationFn(),
      onMutate: (_) async {
        final oldValue = ZenQueryCache.instance.getCachedData(queryKey);
        ZenQueryCache.instance.clearCacheEntry(queryKey);
        return oldValue;
      },
      onSuccess: (_, __, context) => onSuccess?.call(context),
      onError: (err, _, context) {
        if (context != null) {
          ZenQueryCache.instance.setQueryData(
            queryKey,
            (_) => context,
          );
        }
        onError?.call(err);
      },
    );
  }
}
