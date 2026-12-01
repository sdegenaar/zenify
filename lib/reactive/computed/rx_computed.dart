// lib/reactive/computed/rx_computed.dart
import 'package:flutter/foundation.dart';
import '../core/rx_batch.dart';
import '../core/rx_value.dart';
import '../core/rx_tracking.dart';
import '../core/rx_error_handling.dart';

/// A computed reactive value that automatically updates when its dependencies change.
///
/// Uses push-pull lazy evaluation:
/// - Unread computeds with no listeners mark themselves dirty and skip
///   recomputation until [value], [hasError], [lastError], [tryGetValue], or
///   [valueOr] is read (or a listener attaches).
/// - Listened computeds evaluate once per [Rx.batch] or diamond dependency graph
///   and suppress notifications when the derived value is unchanged.
class RxComputed<T> extends ValueNotifier<T>
    implements RxBatchableNotifier, RxBatchableComputed {
  final T Function() _computation;
  final Set<ValueNotifier> _dependencies = {};
  final Set<VoidCallback> _dependentComputeds = {};
  final List<VoidCallback> _disposers = [];
  bool _disposed = false;
  bool _computing = false;
  bool _dirty = false;
  bool _suppressSuperNotify = false;
  RxException? _lastError;

  RxComputed._(super.initialValue, this._computation);

  factory RxComputed(T Function() computation) {
    final trackedDeps = <ValueNotifier>{};

    RxTracking.setTrackerWithoutRebuild((notifier) {
      trackedDeps.add(notifier);
    });

    late T initialValue;
    RxException? initError;

    try {
      initialValue = computation();
    } catch (e, stack) {
      initError = RxException.withTimestamp(
        // coverage:ignore-line
        'Error in computed value initialization',
        originalError: e,
        stackTrace: stack,
      );
      rethrow;
    } finally {
      RxTracking.clearTracker();
    }

    final instance = RxComputed._(initialValue, computation);
    instance._lastError = initError;

    for (final dep in trackedDeps) {
      instance._subscribeToDep(dep);
    }

    return instance;
  }

  /// Whether this computed value has been disposed
  @override
  bool get isDisposed => _disposed;

  /// Whether external listeners (e.g. `ZenObserver`, `ZenWorker`, `addListener`)
  /// are currently attached.
  @override
  bool get hasExternalListeners => hasListeners;

  /// Get the dependencies this computed value relies on
  Set<ValueNotifier> get dependencies => Set.unmodifiable(_dependencies);

  /// Get the last error that occurred during computation
  RxException? get lastError {
    _recomputeIfDirty();
    return _lastError;
  }

  /// Whether the computed value has an error
  bool get hasError {
    _recomputeIfDirty();
    return _lastError != null;
  }

  static (T, Set<ValueNotifier>) _computeAndTrackDependencies<T>(
      T Function() computation) {
    final trackedDeps = <ValueNotifier>{};

    RxTracking.setTrackerWithoutRebuild((notifier) {
      trackedDeps.add(notifier);
    });

    try {
      final result = computation();
      return (result, trackedDeps);
    } finally {
      RxTracking.clearTracker();
    }
  }

  void _addDependentComputed(VoidCallback callback) {
    if (_disposed) return;
    _dependentComputeds.add(callback);
  }

  void _removeDependentComputed(VoidCallback callback) {
    _dependentComputeds.remove(callback);
  }

  void _subscribeToDep(ValueNotifier dep) {
    if (_dependencies.add(dep)) {
      if (dep is Rx) {
        dep.addComputedListener(_markDirty);
      } else if (dep is RxComputed) {
        dep._addDependentComputed(_markDirty);
      } else {
        dep.addListener(_onExternalNotifierChanged);
      }
    }
  }

  void _unsubscribeFromDep(ValueNotifier dep) {
    if (dep is Rx) {
      dep.removeComputedListener(_markDirty);
    } else if (dep is RxComputed) {
      dep._removeDependentComputed(_markDirty);
    } else {
      try {
        dep.removeListener(_onExternalNotifierChanged);
        // coverage:ignore-start
      } catch (_) {
        // Ignore if an external ValueNotifier was already disposed
      }
      // coverage:ignore-end
    }
  }

  void _onExternalNotifierChanged() {
    RxBatch.run(_markDirty);
  }

  /// Mark phase: marks this computed dirty without running [_computation] yet,
  /// propagates dirtiness to downstream computeds, and schedules pull evaluation
  /// only if external listeners are attached.
  void _markDirty() {
    if (_disposed) return;
    if (!_dirty) {
      _dirty = true;
      if (_dependentComputeds.isNotEmpty) {
        for (final callback in _dependentComputeds.toList()) {
          callback();
        }
      }
    }
    if (hasListeners) {
      RxBatch.scheduleComputed(this);
    }
  }

  /// Pull phase: recomputes only if dirty, updating dependency links and
  /// queuing external listener notification if the value changed.
  bool _recomputeIfDirty({bool force = false}) {
    if (_disposed || _computing) return false;
    if (!_dirty && !force) return false;

    _computing = true;
    _dirty = false;
    var valueChanged = false;
    try {
      final result = _computeAndTrackDependencies(_computation);
      final newValue = result.$1;
      final newDeps = result.$2;

      // Clear any previous error
      _lastError = null;

      // Diff dependency subscriptions
      for (final oldDep in _dependencies.toList()) {
        if (!newDeps.contains(oldDep)) {
          _unsubscribeFromDep(oldDep);
          _dependencies.remove(oldDep);
        }
      }
      for (final dep in newDeps) {
        _subscribeToDep(dep);
      }

      if (super.value != newValue) {
        valueChanged = true;
        _suppressSuperNotify = true;
        try {
          super.value = newValue;
        } finally {
          _suppressSuperNotify = false;
        }
      }
    } catch (e, stack) {
      _lastError = RxException.withTimestamp(
        'Error in computed value update',
        originalError: e,
        stackTrace: stack,
      );

      // Log but don't throw - computed values should be resilient
      if (getRxErrorConfig().logErrors) {
        debugPrint('RxComputed Error: $_lastError');
      }
    } finally {
      _computing = false;
    }

    if (valueChanged && hasListeners) {
      RxBatch.scheduleNotifier(this);
    }
    return valueChanged;
  }

  @override
  void flushComputedIfDirty() {
    _recomputeIfDirty();
  }

  @override
  void flushBatchNotification() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }

  @override
  void notifyListeners() {
    if (_suppressSuperNotify || _disposed) return;
    super.notifyListeners();
  }

  @override
  void addListener(VoidCallback listener) {
    // Sync stale cached value before attaching the first listener so future
    // `super.value != newValue` comparisons always have a fresh baseline.
    if (!hasListeners && _dirty) {
      _recomputeIfDirty();
    }
    super.addListener(listener);
  }

  @override
  T get value {
    RxTracking.track(this);
    _recomputeIfDirty();
    return super.value;
  }

  /// Get value with error handling
  @Deprecated('Use value or valueOr(fallback) with lastError instead. '
      'Will be removed in v3.0.0.')
  // ignore: deprecated_member_use_from_same_package
  RxResult<T> tryGetValue() {
    _recomputeIfDirty();
    if (_lastError != null) {
      // ignore: deprecated_member_use_from_same_package
      return RxResult.failure(_lastError!);
    }
    // ignore: deprecated_member_use_from_same_package
    return RxResult.success(value);
  }

  /// Get value or fallback if there's an error
  T valueOr(T fallback) {
    _recomputeIfDirty();
    if (_lastError != null) {
      return fallback;
    }
    return value;
  }

  @override
  set value(T newValue) {
    throw UnsupportedError(
        'Cannot set value of computed reactive. Use dependencies instead.');
  }

  /// Force recomputation of the value immediately.
  void refresh() {
    if (_disposed) return;
    RxBatch.run(() {
      final changed = _recomputeIfDirty(force: true);
      if (changed && _dependentComputeds.isNotEmpty) {
        for (final callback in _dependentComputeds.toList()) {
          callback();
        }
      }
    });
  }

  /// Register a callback invoked when this computed value is disposed.
  void addDisposer(VoidCallback disposer) {
    if (_disposed) return;
    _disposers.add(disposer);
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _dirty = false;

    for (final disposer in _disposers) {
      disposer();
    }
    _disposers.clear();

    for (final dep in _dependencies) {
      _unsubscribeFromDep(dep);
    }
    _dependencies.clear();
    _dependentComputeds.clear();

    super.dispose();
  }

  @override
  String toString() =>
      'RxComputed<$T>(${super.value}, deps: ${_dependencies.length}, disposed: $_disposed, hasError: ${_lastError != null})';
}

// Rest of the file remains the same...
RxComputed<T> computed<T>(T Function() computation) {
  return RxComputed<T>(computation);
}

extension RxComputedExtensions<T> on Rx<T> {
  RxComputed<R> map<R>(R Function(T value) mapper) {
    return computed(() => mapper(value));
  }

  RxComputed<T?> where(bool Function(T value) predicate) {
    return computed(() => predicate(value) ? value : null);
  }

  RxComputed<R> combineWith<U, R>(Rx<U> other, R Function(T a, U b) combiner) {
    return computed(() => combiner(value, other.value));
  }
}

extension RxCombine on Never {
  static RxComputed<R> combine2<T1, T2, R>(
    Rx<T1> rx1,
    Rx<T2> rx2,
    R Function(T1, T2) combiner,
  ) {
    return computed(() => combiner(rx1.value, rx2.value));
  }

  static RxComputed<R> combine3<T1, T2, T3, R>(
    Rx<T1> rx1,
    Rx<T2> rx2,
    Rx<T3> rx3,
    R Function(T1, T2, T3) combiner,
  ) {
    return computed(() => combiner(rx1.value, rx2.value, rx3.value));
  }

  static RxComputed<R> combine4<T1, T2, T3, T4, R>(
    Rx<T1> rx1,
    Rx<T2> rx2,
    Rx<T3> rx3,
    Rx<T4> rx4,
    R Function(T1, T2, T3, T4) combiner,
  ) {
    return computed(() => combiner(rx1.value, rx2.value, rx3.value, rx4.value));
  }
}
