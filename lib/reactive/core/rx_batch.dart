// lib/reactive/core/rx_batch.dart

/// Internal interface for reactive notifiers participating in [RxBatch].
abstract class RxBatchableNotifier {
  bool get isDisposed;

  /// Flush deferred listener notifications at the end of a batch.
  void flushBatchNotification();
}

/// Internal interface for computed values participating in push-pull batching.
abstract class RxBatchableComputed {
  bool get isDisposed;
  bool get hasExternalListeners;

  /// Recompute if dirty; if the value changed, queue external notification.
  void flushComputedIfDirty();
}

/// Coordinates batched reactive mutations and glitch-free diamond propagation.
///
/// Exposed publicly via `Rx.batch<T>(T Function() fn)`.
class RxBatch {
  RxBatch._(); // coverage:ignore-line

  static int _batchDepth = 0;
  static bool _flushing = false;

  static final Set<RxBatchableNotifier> _pendingNotifiers =
      <RxBatchableNotifier>{};
  static final Set<RxBatchableComputed> _pendingComputeds =
      <RxBatchableComputed>{};

  /// Whether a reactive batch is currently active.
  static bool get isBatching => _batchDepth > 0;

  /// Execute [fn] inside a reactive batch.
  ///
  /// All `Rx` writes inside [fn] update their underlying values immediately,
  /// while listener notifications and listened `RxComputed` re-evaluations are
  /// coalesced and flushed once when the outermost batch completes.
  ///
  /// Nested `Rx.batch()` calls are supported and flush only when the outermost
  /// batch exits.
  static T run<T>(T Function() fn) {
    _batchDepth++;
    try {
      return fn();
    } finally {
      _batchDepth--;
      if (_batchDepth == 0) {
        _flush();
      }
    }
  }

  /// Queue a reactive notifier to fire listeners when the current batch flushes.
  static void scheduleNotifier(RxBatchableNotifier notifier) {
    _pendingNotifiers.add(notifier);
  }

  /// Queue a dirty listened [RxBatchableComputed] for pull evaluation on flush.
  static void scheduleComputed(RxBatchableComputed computed) {
    _pendingComputeds.add(computed);
  }

  /// Flush immediately if no explicit batch is currently open.
  static void flushIfNotBatching() {
    if (_batchDepth == 0) {
      _flush();
    }
  }

  static void _flush() {
    if (_flushing) return;
    _flushing = true;
    try {
      while (_pendingComputeds.isNotEmpty || _pendingNotifiers.isNotEmpty) {
        // Phase 1: Pull dirty listened computeds.
        // Reading an upstream dirty RxComputed automatically pulls it first,
        // guaranteeing topological order and single evaluation on diamonds.
        if (_pendingComputeds.isNotEmpty) {
          final computeds = _pendingComputeds.toList();
          _pendingComputeds.clear();
          for (final computed in computeds) {
            if (!computed.isDisposed && computed.hasExternalListeners) {
              computed.flushComputedIfDirty();
            }
          }
        }

        // Phase 2: Notify all pending Rx and changed RxComputed listeners.
        if (_pendingNotifiers.isNotEmpty) {
          final notifiers = _pendingNotifiers.toList();
          _pendingNotifiers.clear();
          for (final notifier in notifiers) {
            if (!notifier.isDisposed) {
              notifier.flushBatchNotification();
            }
          }
        }
      }
    } finally {
      _flushing = false;
    }
  }

  /// Reset batch state (called by `Zen.reset()`).
  static void reset() {
    _batchDepth = 0;
    _flushing = false;
    _pendingNotifiers.clear();
    _pendingComputeds.clear();
  }
}
