// lib/di/zen_lifecycle.dart
import 'package:flutter/widgets.dart';
import '../controllers/zen_controller.dart';
import '../core/zen_container.dart';
import '../core/zen_logger.dart';
import '../core/zen_scope.dart';

/// Manages lifecycle events for controllers and queries within a [ZenContainer].
class ZenLifecycleManager {
  /// Global lifecycle manager facade backed by [ZenContainer.global].
  static ZenLifecycleManager get instance =>
      ZenContainer.global.lifecycleManager;

  final ZenContainer? _container;

  /// The owning [ZenContainer] for this lifecycle manager.
  ZenContainer get container => _container ?? ZenContainer.global;

  /// Creates a lifecycle manager bound to [container] (defaults to [ZenContainer.global]).
  ZenLifecycleManager({ZenContainer? container}) : _container = container;

  // App lifecycle observer
  _ZenAppLifecycleObserver? _lifecycleObserver;

  // Generic lifecycle listeners
  final List<void Function(AppLifecycleState)> _lifecycleListeners = [];

  void initializeController(ZenController controller) {
    try {
      if (!controller.isInitialized) {
        try {
          controller.onInit();
        } catch (_) {
          controller.restoreParentOnInitError();
          rethrow;
        }

        // Schedule onReady to be called after the current frame (if in widget context)
        // For pure DI tests, call onReady immediately
        try {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!controller.isDisposed) {
              controller.onReady();
            }
          });
          // coverage:ignore-start
        } catch (_) {
          // WidgetsBinding not initialized - we're in a pure unit test
          // Call onReady immediately
          if (!controller.isDisposed) {
            controller.onReady();
          }
        }
        // coverage:ignore-end
      }
    } catch (e, stack) {
      ZenLogger.logError(
          'Error initializing controller ${controller.runtimeType}', e, stack);
    }
  }

  /// Initialize the app lifecycle observer
  void initLifecycleObserver() {
    if (_lifecycleObserver == null) {
      try {
        _lifecycleObserver = _ZenAppLifecycleObserver(this);
        WidgetsBinding.instance.addObserver(_lifecycleObserver!);
        ZenLogger.logDebug('Zen lifecycle observer initialized');
        // coverage:ignore-start
      } catch (_) {
        // WidgetsBinding not initialized - skip lifecycle observer for pure unit tests
        _lifecycleObserver = null;
      }
      // coverage:ignore-end
    }
  }

  /// Add a listener for app lifecycle changes (idempotent)
  void addLifecycleListener(void Function(AppLifecycleState) listener) {
    if (!_lifecycleListeners.contains(listener)) {
      _lifecycleListeners.add(listener);
    }
  }

  /// Remove a listener for app lifecycle changes
  void removeLifecycleListener(void Function(AppLifecycleState) listener) {
    _lifecycleListeners.remove(listener);
  }

  /// Get all controllers from all active scopes in this container without duplicates.
  List<ZenController> _getAllControllers() {
    final controllers = <ZenController>{};
    final allScopes = _getAllScopes();

    for (final scope in allScopes) {
      if (!scope.isDisposed) {
        controllers.addAll(scope.findOwnOfType<ZenController>());
      }
    }

    return controllers.toList();
  }

  /// Get all active scopes belonging to this container.
  List<ZenScope> _getAllScopes() {
    final targetContainer = container;
    if (targetContainer.isDisposed) return const [];

    final allScopes = <ZenScope>[];
    final visited = <String>{};

    void traverseScope(ZenScope scope) {
      if (visited.contains(scope.id) || scope.isDisposed) return;

      visited.add(scope.id);
      allScopes.add(scope);

      for (final child in scope.childScopes) {
        traverseScope(child);
      }
    }

    traverseScope(targetContainer.rootScope);

    for (final scope in targetContainer.activeScopes) {
      traverseScope(scope);
    }

    return allScopes;
  }

  /// Clean up resources
  void dispose() {
    if (_lifecycleObserver != null) {
      // Only remove observer if WidgetsBinding is initialized
      // This allows pure DI tests without requiring Flutter bindings
      try {
        WidgetsBinding.instance.removeObserver(_lifecycleObserver!);
      } catch (_) {
        // WidgetsBinding not initialized - nothing to remove
      }
      _lifecycleObserver = null;
    }
    _lifecycleListeners.clear();
  }
}

/// Monitors app lifecycle events and forwards them to a single [ZenLifecycleManager].
class _ZenAppLifecycleObserver extends WidgetsBindingObserver {
  final ZenLifecycleManager _manager;

  _ZenAppLifecycleObserver(this._manager);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 1. Notify generic listeners (like ZenQueryCache and ZenStreamQuery)
    for (final listener in List<void Function(AppLifecycleState)>.of(
        _manager._lifecycleListeners)) {
      try {
        listener(state);
      } catch (e, stack) {
        ZenLogger.logError('Error in lifecycle listener', e, stack);
      }
    }

    // 2. Notify controllers scoped to this container
    final allControllers = _manager._getAllControllers();

    switch (state) {
      case AppLifecycleState.resumed:
        _notifyControllers(allControllers, (c) => c.onResume());
        _resumeQueries();
        break;
      case AppLifecycleState.inactive:
        _notifyControllers(allControllers, (c) => c.onInactive());
        _pauseQueries();
        break;
      case AppLifecycleState.paused:
        _notifyControllers(allControllers, (c) => c.onPause());
        _pauseQueries();
        break;
      case AppLifecycleState.detached:
        _notifyControllers(allControllers, (c) => c.onDetached());
        break;
      case AppLifecycleState.hidden:
        _notifyControllers(allControllers, (c) => c.onHidden());
        _pauseQueries();
        break;
    }
  }

  void _pauseQueries() {
    try {
      final queries = _manager.container.queryCache.getAllQueries();
      for (final query in queries) {
        if (query.config.autoPauseOnBackground) {
          query.pause();
        }
      }
      ZenLogger.logDebug('Paused ${queries.length} queries');
      // coverage:ignore-start
    } catch (e, stack) {
      ZenLogger.logError('Error pausing queries', e, stack);
    }
    // coverage:ignore-end
  }

  void _resumeQueries() {
    try {
      final queries = _manager.container.queryCache.getAllQueries();
      for (final query in queries) {
        query.resume();
      }
      ZenLogger.logDebug('Resumed ${queries.length} queries');
      // coverage:ignore-start
    } catch (e, stack) {
      ZenLogger.logError('Error resuming queries', e, stack);
    }
    // coverage:ignore-end
  }

  void _notifyControllers(
      List<ZenController> controllers, Function(ZenController) callback) {
    for (final controller in controllers) {
      if (!controller.isDisposed) {
        try {
          callback(controller);
        } catch (e, stack) {
          ZenLogger.logError(
              'Error in lifecycle method for controller ${controller.runtimeType}',
              e,
              stack);
        }
      }
    }
  }
}
