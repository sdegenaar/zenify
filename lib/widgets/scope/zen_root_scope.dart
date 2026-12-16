// lib/widgets/scope/zen_root_scope.dart
import 'package:flutter/widgets.dart';
import '../../core/zen_container.dart';
import '../../core/zen_container_observer.dart';
import '../../core/zen_exception.dart';
import '../../core/zen_logger.dart';
import '../../core/zen_module.dart';
import '../../core/zen_override.dart';
import '../../query/core/zen_storage.dart';
import '../../query/queue/zen_mutation_queue.dart';
import 'zen_provider.dart';

/// Root widget that binds an isolated [ZenContainer] and its `rootScope` into
/// the Flutter widget tree.
///
/// Wrap your app (or widget test) in [ZenRootScope] to achieve complete state
/// isolation with zero global singletons and zero `Zen.reset()` teardown:
///
/// ```dart
/// // Production app — creates, initializes, and disposes its own ZenContainer
/// runApp(
///   ZenRootScope(
///     storage: myStorage,
///     modules: [AppModule()],
///     observers: [CrashlyticsObserver()],
///     child: const MyApp(),
///   ),
/// );
///
/// // Isolated widget test — override any root or route-scoped dependency
/// await tester.pumpWidget(
///   ZenRootScope(
///     modules: [AppModule()],
///     overrides: [
///       ZenOverride.value<ApiClient>(FakeApiClient()),
///     ],
///     child: const MyApp(),
///   ),
/// );
/// ```
///
/// ### Ownership
/// - Use the default [ZenRootScope] constructor to create, initialize, and
///   automatically dispose an owned [ZenContainer] on unmount. Configuration
///   parameters ([storage], [mutationHandlers], [networkStream], [modules],
///   [overrides], [observers], [onInit]) are read once when the container is
///   created; provide a new [Key] if you want to recreate the container with
///   different configuration.
/// - Use [ZenRootScope.value] to bind an externally managed [ZenContainer].
///   Borrowed containers are **not** disposed on unmount.
///
/// ### Frame-1 Rendering vs. Async Startup
/// - When [loading] is omitted, [child] renders immediately on frame 1 while
///   async [storage] hydration and `module.onInit()` finish in the background.
/// - If frame-1 widgets depend on async `module.onInit()` completing first,
///   pass a [loading] widget (and optional [onError] builder).
///
/// ### Widget-Tree Scope Integration
/// [ZenRootScope] exposes both its [ZenContainer] (`context.zenContainer`) and
/// its `container.rootScope` (`context.zenScope`), so child [ZenProvider],
/// [ZenRoute], and `ZenQueryConsumer` widgets automatically inherit this
/// container's root dependencies, query cache, mutation queue, and overrides.
class ZenRootScope extends StatefulWidget {
  /// The subtree that receives this container and root scope.
  final Widget child;

  /// Externally owned [ZenContainer] supplied via [ZenRootScope.value].
  ///
  /// Null for owned containers created by the default [ZenRootScope] constructor.
  final ZenContainer? container;

  /// Optional storage backend for offline query caching & mutation persistence.
  final ZenStorage? storage;

  /// Optional offline mutation replay handlers.
  final Map<String, ZenMutationHandler>? mutationHandlers;

  /// Optional connectivity stream (`true` = online, `false` = offline).
  final Stream<bool>? networkStream;

  /// Optional root-level [ZenModule]s registered synchronously on mount and
  /// initialized asynchronously via `onInit`.
  final List<ZenModule>? modules;

  /// Dependency overrides applied across this container's root and child scopes.
  final List<ZenOverride> overrides;

  /// Observers receiving structured lifecycle & error events from this container.
  final List<ZenContainerObserver> observers;

  /// Synchronous setup callback invoked on the created container before the
  /// first frame renders (ideal for quick `container.put(...)` setup).
  final void Function(ZenContainer container)? onInit;

  /// Optional widget rendered while async [storage] hydration and module
  /// `onInit` complete. When omitted, [child] renders immediately on frame 1.
  final Widget? loading;

  /// Optional error builder shown if async startup fails.
  final Widget Function(Object error, VoidCallback retry)? onError;

  /// Whether to register DevTools service extensions in debug mode.
  final bool registerDevTools;

  /// Optional name for the owned [ZenContainer] (for debugging/DevTools).
  final String? name;

  /// Creates a [ZenRootScope] that owns, initializes, and automatically
  /// disposes its own isolated [ZenContainer] on unmount.
  const ZenRootScope({
    super.key,
    required this.child,
    this.storage,
    this.mutationHandlers,
    this.networkStream,
    this.modules,
    this.overrides = const [],
    this.observers = const [],
    this.onInit,
    this.loading,
    this.onError,
    this.registerDevTools = true,
    this.name,
  }) : container = null;

  /// Binds an externally owned [container] into the widget tree without taking
  /// ownership of its lifecycle (the [container] is **not** disposed on unmount).
  ///
  /// Configure storage, modules, overrides, and observers directly on [container].
  const ZenRootScope.value({
    super.key,
    required ZenContainer this.container,
    required this.child,
  })  : storage = null,
        mutationHandlers = null,
        networkStream = null,
        modules = null,
        overrides = const [],
        observers = const [],
        onInit = null,
        loading = null,
        onError = null,
        registerDevTools = false,
        name = null;

  /// Finds the nearest [ZenContainer] above [context], throwing
  /// [ZenScopeNotFoundException] if no [ZenRootScope] ancestor exists.
  ///
  /// When [listen] is `true` (default), registers an [InheritedWidget]
  /// dependency so the widget rebuilds if the ancestor container changes.
  /// Pass `listen: false` in event callbacks (`onTap`, `onPressed`) or
  /// lifecycle methods (`initState`) to look up the container without
  /// subscribing.
  static ZenContainer of(BuildContext context, {bool listen = true}) {
    final container = maybeOf(context, listen: listen);
    if (container == null) {
      throw ZenScopeNotFoundException(widgetType: 'ZenRootScope');
    }
    return container;
  }

  /// Finds the nearest [ZenContainer] above [context], or returns `null`.
  ///
  /// When [listen] is `true` (default), registers an [InheritedWidget]
  /// dependency. Pass `listen: false` in event callbacks (`onTap`, `onPressed`)
  /// or lifecycle methods (`initState`).
  static ZenContainer? maybeOf(BuildContext context, {bool listen = true}) {
    final provider = listen
        ? context.dependOnInheritedWidgetOfExactType<ZenContainerProvider>()
        : context.getInheritedWidgetOfExactType<ZenContainerProvider>();
    return provider?.container;
  }

  @override
  State<ZenRootScope> createState() => _ZenRootScopeState();
}

class _ZenRootScopeState extends State<ZenRootScope> {
  late ZenContainer _container;
  late bool _isOwner;
  List<ZenModule> _loadedModules = const [];
  bool _isAsyncReady = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _setupContainer();
  }

  void _setupContainer() {
    if (widget.container != null) {
      _container = widget.container!;
      _isOwner = false;
      _loadedModules = const [];
      _isAsyncReady = true;
      _error = null;
      return;
    }

    _container = ZenContainer(
      name: widget.name ?? 'RootScope',
      overrides: widget.overrides,
      observers: widget.observers,
    );
    _isOwner = true;
    _isAsyncReady = false;
    _error = null;

    // Wire lifecycle observers, storage, mutation handlers, and connectivity
    // synchronously BEFORE onInit / module.register so frame-1 persisted queries
    // and offline-aware services immediately see the configured runtime.
    _container.configureSync(
      storage: widget.storage,
      mutationHandlers: widget.mutationHandlers,
      networkStream: widget.networkStream,
    );

    // Run synchronous setup before the first frame renders.
    widget.onInit?.call(_container);

    // Register modules synchronously in topological order so dependencies
    // are immediately available on frame 1 and visible in container.hasModule().
    final modules = widget.modules;
    if (modules != null && modules.isNotEmpty) {
      final loadOrder = ZenModuleRegistry.resolveDependencyOrder(modules);
      _loadedModules = loadOrder;
      for (final mod in loadOrder) {
        mod.register(_container.rootScope);
        _container.trackModule(mod);
      }
    } else {
      _loadedModules = const [];
    }

    _runAsyncStartup();
  }

  Future<void> _runAsyncStartup() async {
    final container = _container;
    final loadedModules = _loadedModules;
    try {
      await container.initAsync(
        storage: widget.storage,
        registerDevTools: widget.registerDevTools,
      );

      for (final mod in loadedModules) {
        if (!mounted || container.isDisposed) return;
        await mod.onInit(container.rootScope);
      }

      if (!mounted || container.isDisposed) return;
      _isAsyncReady = true;
      if (widget.loading != null || _error != null) {
        setState(() {
          _error = null;
        });
      }
    } catch (e, stack) {
      if (!mounted || container.isDisposed) return;
      if (widget.loading != null || widget.onError != null) {
        setState(() {
          _error = e;
        });
      } else {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: e,
            stack: stack,
            library: 'zenify',
            context: ErrorDescription(
              'during async startup of ZenRootScope(${container.name})',
            ),
          ),
        );
      }
    }
  }

  void _retry() {
    if (!_isOwner) return;
    _disposeOwnedContainer();
    setState(() {
      _setupContainer();
    });
  }

  void _disposeOwnedContainer() {
    if (!_isOwner || _container.isDisposed) return;

    for (final mod in _loadedModules.reversed) {
      try {
        mod.onDispose(_container.rootScope);
        // coverage:ignore-start
      } catch (e, stack) {
        ZenLogger.logError('Error disposing module ${mod.name}', e, stack);
      }
      // coverage:ignore-end
    }
    _loadedModules = const [];

    _container.dispose();
  }

  @override
  void didUpdateWidget(ZenRootScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.container, oldWidget.container)) {
      _disposeOwnedContainer();
      _setupContainer();
    }
  }

  @override
  void dispose() {
    _disposeOwnedContainer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      if (widget.onError != null) {
        return widget.onError!(_error!, _retry);
      }
      return _buildDefaultErrorWidget(context);
    }

    if (widget.loading != null && !_isAsyncReady) {
      return widget.loading!;
    }

    return ZenContainerProvider(
      container: _container,
      child: ZenScopeProvider(
        scope: _container.rootScope,
        child: widget.child,
      ),
    );
  }

  Widget _buildDefaultErrorWidget(BuildContext context) {
    final isDark =
        MediaQuery.maybePlatformBrightnessOf(context) == Brightness.dark;
    final background =
        isDark ? const Color(0xFF121212) : const Color(0xFFFFFFFF);
    final foreground =
        isDark ? const Color(0xFFE0E0E0) : const Color(0xFF212121);
    return ColoredBox(
      color: background,
      child: DefaultTextStyle(
        style: TextStyle(
          color: foreground,
          fontSize: 14,
          fontWeight: FontWeight.normal,
          decoration: TextDecoration.none,
        ),
        child: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Failed to initialize ZenRootScope',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  _error.toString(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFF9E9E9E)),
                ),
                const SizedBox(height: 16),
                Semantics(
                  button: true,
                  label: 'Retry',
                  child: GestureDetector(
                    onTap: _retry,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2196F3),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'Retry',
                        style: TextStyle(
                          color: Color(0xFFFFFFFF),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Internal [InheritedWidget] exposing [ZenContainer] to descendants.
///
/// Hidden from public barrel exports — use [ZenRootScope.of],
/// [ZenRootScope.maybeOf], `context.zenContainer`, or `context.zenContainerRequired`.
class ZenContainerProvider extends InheritedWidget {
  final ZenContainer container;

  const ZenContainerProvider({
    super.key,
    required this.container,
    required super.child,
  });

  @override
  bool updateShouldNotify(ZenContainerProvider oldWidget) =>
      !identical(container, oldWidget.container);
}

/// Convenience [BuildContext] extensions for accessing the nearest [ZenContainer].
extension ZenContainerContextExtension on BuildContext {
  /// Nearest ancestor [ZenContainer] from [ZenRootScope], or `null` if none.
  ZenContainer? get zenContainer => ZenRootScope.maybeOf(this);

  /// Nearest ancestor [ZenContainer] from [ZenRootScope] (throws if missing).
  ZenContainer get zenContainerRequired => ZenRootScope.of(this);
}
