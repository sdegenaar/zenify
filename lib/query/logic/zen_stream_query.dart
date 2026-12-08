import 'dart:async';
import 'package:flutter/widgets.dart';
import '../../controllers/zen_controller.dart';
import '../../core/zen_container.dart';
import '../../core/zen_logger.dart';
import '../../core/zen_scope.dart';
import '../../reactive/core/rx_value.dart';
import '../../workers/zen_workers.dart';
import '../query.dart';

/// A reactive query wrapper for Streams with [ZenQueryCache] and DevTools visibility.
class ZenStreamQuery<T> extends ZenController {
  /// Normalized unique key for this stream query (accepts String, List, or any Object).
  final String queryKey;

  /// Factory returning the stream to subscribe to.
  final Stream<T> Function() streamFn;

  /// Resolved configuration (merged with [ZenQueryClient] defaults).
  final ZenQueryConfig config;

  /// Optional scope - if provided, stream query will be tied to this scope.
  final ZenScope? scope;

  /// The [ZenContainer] owning this stream query's cache and lifecycle hooks.
  @override
  final ZenContainer container;

  /// Whether to automatically dispose when scope disposes.
  final bool autoDispose;

  /// Tags for group-based invalidation and DevTools filtering.
  final List<String> tags;

  // Reactive State
  final Rx<T?> data;
  final Rx<Object?> error = Rx<Object?>(null);
  final Rx<ZenQueryStatus> status = Rx<ZenQueryStatus>(ZenQueryStatus.idle);

  StreamSubscription<T>? _subscription;
  DateTime? _lastEventTime;
  bool _isPaused = false;
  bool _isDisposed = false;
  ZenWorker? _statusWorker;

  // Derived State
  RxBool get isLoading =>
      _isLoadingNotifier ??= RxBool(status.value == ZenQueryStatus.loading);
  RxBool? _isLoadingNotifier;

  bool get hasData => data.value != null;
  bool get hasError => error.value != null;

  /// Timestamp of the last received stream event (used by DevTools and cache mirroring).
  DateTime? get lastEventTime => _lastEventTime;

  /// Cache key under which this stream query and its latest value are registered.
  String get cacheKey => scope != null ? '${scope!.id}:$queryKey' : queryKey;

  @override
  bool get isDisposed => _isDisposed;

  static ZenContainer _resolveContainer(
    ZenContainer? container,
    ZenScope? scope,
  ) =>
      container ??
      scope?.container ??
      ZenController.currentParentController?.container ??
      ZenContainer.global;

  /// Resolve configuration using QueryClient pattern
  static ZenQueryConfig<T> _resolveConfig<T>(
    ZenQueryConfig? instanceConfig,
    ZenScope? scope,
    ZenContainer container,
  ) {
    try {
      final client = scope?.findOrNull<ZenQueryClient>() ??
          container.findOrNull<ZenQueryClient>();
      if (client != null) {
        return client.resolveQueryConfig<T>(instanceConfig);
      }
    } catch (_) {
      // QueryClient not registered, use defaults
    }

    if (instanceConfig == null) {
      return ZenQueryConfig.defaults.cast<T>();
    }
    return ZenQueryConfig.defaults.cast<T>().merge(instanceConfig.cast<T>());
  }

  ZenStreamQuery({
    required Object queryKey,
    required this.streamFn,
    ZenQueryConfig? config,
    T? initialData,
    this.scope,
    ZenContainer? container,
    this.autoDispose = true,
    bool autoSubscribe = true,
    List<String>? tags,
  })  : container = _resolveContainer(container, scope),
        queryKey = QueryKey.normalize(queryKey),
        config = _resolveConfig<T>(
          config,
          scope,
          _resolveContainer(container, scope),
        ),
        tags = List.unmodifiable(tags ?? const []),
        data = Rx<T?>(initialData) {
    // AUTOMATIC CHILD CONTROLLER TRACKING
    if (ZenController.currentParentController != null &&
        !ZenController.currentParentController!.isDisposed) {
      ZenController.currentParentController!.trackController(this);
    }

    if (initialData != null) {
      status.value = ZenQueryStatus.success;
      _lastEventTime = DateTime.now();
    }

    _initReactiveProperties();

    if (scope != null) {
      _registerInScope();
    } else {
      this.container.queryCache.registerStream(this);
    }

    if (initialData != null) {
      this
          .container
          .queryCache
          .updateStreamCache(cacheKey, initialData, _lastEventTime!);
    }

    if (autoSubscribe) {
      subscribe();
    }

    this
        .container
        .lifecycleManager
        .addLifecycleListener(_handleLifecycleChange);
  }

  void _initReactiveProperties() {
    _statusWorker = ZenWorkers.ever(status, (s) {
      if (!_isDisposed) {
        _isLoadingNotifier?.value = s == ZenQueryStatus.loading;
      }
    });
  }

  void _registerInScope() {
    container.queryCache.registerScopedStream(this, cacheKey, scope!.id);
    if (autoDispose) {
      scope!.registerDisposer(() {
        if (!_isDisposed) {
          dispose();
        }
      });
    }
  }

  void subscribe() {
    if (_subscription != null || _isDisposed) return;

    if (!hasData) {
      status.value = ZenQueryStatus.loading;
    }
    error.value = null;

    try {
      final stream = streamFn();
      _subscription = stream.listen(
        (event) {
          if (_isDisposed) return;
          _lastEventTime = DateTime.now();
          data.value = event;
          status.value = ZenQueryStatus.success;
          error.value = null;
          container.queryCache
              .updateStreamCache(cacheKey, event, _lastEventTime!);
        },
        onError: (err, stack) {
          if (_isDisposed) return;
          error.value = err;
          status.value = ZenQueryStatus.error;
          ZenLogger.logError('Stream error [$queryKey]', err, stack);
          container.notifyStreamQueryError(this, err, stack);
        },
      );
    } catch (e, s) {
      if (!_isDisposed) {
        error.value = e;
        status.value = ZenQueryStatus.error;
        container.notifyStreamQueryError(this, e, s);
      }
      ZenLogger.logError('Failed to subscribe to stream [$queryKey]', e, s);
    }
  }

  void unsubscribe() {
    _subscription?.cancel();
    _subscription = null;
    _isPaused = false;
  }

  /// Cancel the current subscription (if any) and re-subscribe to [streamFn].
  ///
  /// Triggered automatically when this stream query is invalidated via
  /// [ZenQueryCache.invalidateQuery] or [ZenQueryCache.invalidateQueries].
  void resubscribe() {
    if (_isDisposed) return;
    unsubscribe();
    subscribe();
  }

  /// Pause the stream subscription without unsubscribing.
  void pause() {
    if (_isPaused || _subscription == null) return;
    _subscription!.pause();
    _isPaused = true;
    ZenLogger.logDebug('Stream paused: $queryKey');
  }

  /// Resume the paused stream subscription.
  void resume() {
    if (!_isPaused || _subscription == null) return;
    _subscription!.resume();
    _isPaused = false;
    ZenLogger.logDebug('Stream resumed: $queryKey');
  }

  void _handleLifecycleChange(AppLifecycleState state) {
    if (!config.autoPauseOnBackground) {
      _propagateLifecycleToController(state);
      return;
    }

    if (state != AppLifecycleState.resumed) {
      pause();
    } else {
      resume();
    }

    _propagateLifecycleToController(state);
  }

  void _propagateLifecycleToController(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        onResume();
        break;
      case AppLifecycleState.paused:
        onPause();
        break;
      case AppLifecycleState.inactive:
        ZenLogger.logInfo('StreamQuery $queryKey inactive');
        onInactive();
        break;
      case AppLifecycleState.detached:
        onDetached();
        break;
      case AppLifecycleState.hidden:
        ZenLogger.logInfo('StreamQuery $queryKey hidden');
        onHidden();
        break;
    }
  }

  void setData(T newData) {
    _lastEventTime = DateTime.now();
    data.value = newData;
    status.value = ZenQueryStatus.success;
    error.value = null;
    container.queryCache.updateStreamCache(cacheKey, newData, _lastEventTime!);
  }

  @override
  void onClose() {
    if (_isDisposed) return;
    _isDisposed = true;

    container.lifecycleManager.removeLifecycleListener(_handleLifecycleChange);
    container.queryCache.unregisterStream(cacheKey);

    unsubscribe();
    _statusWorker?.dispose();

    data.dispose();
    error.dispose();
    status.dispose();
    _isLoadingNotifier?.dispose();

    super.onClose();
  }
}
