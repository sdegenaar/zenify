import 'package:flutter/widgets.dart';
import 'package:zenify/zenify.dart';
import '../../core/zen_container.dart';
import '../../core/zen_override.dart';

/// Widget-scoped dependency injection provider
///
/// ZenProvider provides a [ZenScope] to its descendants via InheritedWidget.
/// It's the foundational widget for hierarchical dependency injection in Zenify.
///
/// Architecture:
/// - Automatic parent scope discovery from widget tree
/// - Supports both direct scope provision and module-based creation
/// - Transitive module dependency resolution in topological order
/// - Clean lifecycle management (widget disposal = `module.onDispose` + scope disposal)
/// - Isolated widget tree DI lookup
///
/// Usage patterns:
///
/// **Pattern 1: Provide an existing scope**
/// ```dart
/// final myScope = ZenScope(name: 'MyScope');
/// myScope.put<MyService>(MyService());
///
/// ZenProvider(
///   scope: myScope,
///   child: MyWidget(),
/// )
/// ```
///
/// **Pattern 2: Create scope from module**
/// ```dart
/// ZenProvider(
///   moduleBuilder: () => MyFeatureModule(),
///   scopeName: 'FeatureScope',
///   child: MyFeatureScreen(),
/// )
/// ```
///
/// The scope is automatically disposed when this widget is removed from the tree
/// (only if created by this widget, not if provided externally).
class ZenProvider extends StatefulWidget {
  /// The child widget to which the scope will be provided
  final Widget child;

  /// An existing scope to provide to descendants.
  /// Use this when you already have a scope instance.
  final ZenScope? scope;

  /// A function that creates a module to be registered in a new scope.
  /// Use this for feature modules with dependencies.
  final ZenModule Function()? moduleBuilder;

  /// Optional name for the scope when creating one via moduleBuilder.
  /// Defaults to the module name if not provided.
  final String? scopeName;

  /// Creates a [ZenProvider] that provides a scope to its descendants.
  ///
  /// Either [scope] or [moduleBuilder] must be provided, but not both.
  const ZenProvider({
    super.key,
    required this.child,
    this.scope,
    this.moduleBuilder,
    this.scopeName,
  })  : assert(
            scope != null || moduleBuilder != null,
            'ZenProvider requires either a scope or a moduleBuilder. '
            'Use ZenProvider(moduleBuilder: () => MyModule(), child: ...) '
            'or ZenProvider.create<T>(create: ..., child: ...) for a single controller.'),
        assert(!(scope != null && moduleBuilder != null),
            'ZenProvider: provide scope OR moduleBuilder, not both.');

  /// Convenience method to create a scope with a single controller.
  ///
  /// This is the recommended way to scope a single controller to a route or widget tree.
  /// If the controller needs dependencies from an enclosing [ZenScope] (such as a
  /// parent [ZenRoute] module or [ZenRootScope]), use [ZenProvider.scoped].
  static ZenProvider create<T extends Object>({
    Key? key,
    required T Function() create,
    String? scopeName,
    required Widget child,
  }) {
    return ZenProvider(
      key: key,
      moduleBuilder: () => _SingleItemModule<T>(
        (_) => create(),
        scopeName ?? 'Scope_${T.toString()}',
      ),
      child: child,
    );
  }

  /// Convenience method to create a scope with a single controller whose factory
  /// receives the newly created [ZenScope].
  ///
  /// Ideal for injecting dependencies from parent scopes (including an enclosing
  /// [ZenRoute] module or [ZenRootScope] with [ZenOverride]s) without touching
  /// the global `Zen.find()` facade or adding an intermediate `Builder`:
  ///
  /// ```dart
  /// ZenProvider.scoped<LoginController>(
  ///   create: (scope) => LoginController(auth: scope.find<AuthService>()),
  ///   child: const LoginPage(),
  /// )
  /// ```
  ///
  /// Skips calling [create] when [T] is overridden in the owning [ZenContainer].
  static ZenProvider scoped<T extends Object>({
    Key? key,
    required T Function(ZenScope scope) create,
    String? scopeName,
    required Widget child,
  }) {
    return ZenProvider(
      key: key,
      moduleBuilder: () => _SingleItemModule<T>(
        create,
        scopeName ?? 'Scope_${T.toString()}',
      ),
      child: child,
    );
  }

  /// Finds the nearest [ZenScope] above [context], throwing
  /// [ZenScopeNotFoundException] if none is found.
  ///
  /// When [listen] is `true` (default), registers an [InheritedWidget]
  /// dependency so the widget rebuilds if the ancestor scope instance changes.
  /// Pass `listen: false` in event callbacks (`onTap`, `onPressed`) or
  /// lifecycle methods (`initState`) to look up the scope without subscribing.
  static ZenScope of(BuildContext context, {bool listen = true}) {
    final scope = maybeOf(context, listen: listen);
    if (scope == null) {
      throw ZenScopeNotFoundException(widgetType: 'ZenProvider');
    }
    return scope;
  }

  /// Finds the nearest [ZenScope] above [context], returning `null` if none is
  /// found.
  ///
  /// When [listen] is `true` (default), registers an [InheritedWidget]
  /// dependency. Pass `listen: false` in event callbacks (`onTap`, `onPressed`)
  /// or lifecycle methods (`initState`).
  ///
  /// **Caution:** Do not chain `ZenProvider.maybeOf(context)?.find<T>()` for
  /// optional dependencies — [ZenScope.find] throws
  /// [ZenDependencyNotFoundException] when the scope exists without [T]. Use
  /// [ZenProvider.findOrNull] or `context.findInScopeOrNull<T>()` instead.
  static ZenScope? maybeOf(BuildContext context, {bool listen = true}) {
    final ZenScopeProvider? provider = listen
        ? context.dependOnInheritedWidgetOfExactType<ZenScopeProvider>()
        : context.getInheritedWidgetOfExactType<ZenScopeProvider>();
    return provider?.scope;
  }

  /// Safely finds an optional dependency [T] in the nearest ancestor [ZenScope],
  /// returning `null` if either no scope exists or [T] is not registered.
  ///
  /// Prefer this (or `context.findInScopeOrNull<T>()`) over
  /// `ZenProvider.maybeOf(context)?.find<T>()`, which throws if the scope
  /// exists without [T].
  ///
  /// Pass `listen: false` in event callbacks (`onTap`, `onPressed`) or
  /// lifecycle methods (`initState`).
  static T? findOrNull<T>(
    BuildContext context, {
    String? tag,
    bool listen = true,
  }) {
    return maybeOf(context, listen: listen)?.findOrNull<T>(tag: tag);
  }

  @override
  State<ZenProvider> createState() => _ZenProviderState();
}

class _ZenProviderState extends State<ZenProvider> {
  late ZenScope _scope;
  late bool _isOwner; // Track if we created the scope (and should dispose it)
  List<ZenModule> _loadedModules = const [];
  bool _isInitialized = false;

  @override
  void initState() {
    super.initState();
    // Initialize immediately if we have a direct scope
    if (widget.scope != null) {
      _scope = widget.scope!;
      _isOwner = false;
      _isInitialized = true;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    // Initialize scope with module if not already done
    if (!_isInitialized && widget.moduleBuilder != null) {
      _initializeScope();
    }
  }

  void _initializeScope() {
    // Auto-discover parent scope from widget tree
    ZenScope? parentScope;
    try {
      if (context.mounted) {
        parentScope = ZenProvider.maybeOf(context);
      }
    } catch (_) {
      // Ignore errors in getting parent scope
    }

    if (parentScope != null) {
      ZenLogger.logDebug('🔗 Found parent scope: ${parentScope.name}');
    }

    // Create a new scope from the module, with parent if available
    final module = widget.moduleBuilder!();
    final scopeName = widget.scopeName ?? module.name;

    // Create the scope with parent
    _scope = ZenScope(name: scopeName, parent: parentScope);
    _isOwner = true;

    ZenLogger.logDebug(
        '✨ Created scope from module: $scopeName (parent: ${parentScope?.name ?? 'none'})');

    // Resolve full transitive dependency graph in topological order
    final loadOrder = ZenModuleRegistry.resolveDependencyOrder([module]);
    _loadedModules = loadOrder;

    for (final mod in loadOrder) {
      ZenLogger.logDebug('📦 Registering module: ${mod.name}');
      mod.register(_scope);
    }

    // Run async initialization in the background
    _runAsyncInitialization(loadOrder, _scope);

    _isInitialized = true;
  }

  void _runAsyncInitialization(List<ZenModule> modules, ZenScope scope) {
    _doAsyncInit(modules, scope);
  }

  Future<void> _doAsyncInit(List<ZenModule> modules, ZenScope scope) async {
    try {
      for (final mod in modules) {
        if (scope.isDisposed) return;
        await mod.onInit(scope);
        if (scope.isDisposed) return;
        ZenLogger.logDebug('✅ Initialized module: ${mod.name}');
      }
      ZenLogger.logInfo('✅ Module ${modules.last.name} fully initialized');
    } catch (e, stack) {
      if (scope.isDisposed) return;
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: e,
          stack: stack,
          library: 'zenify',
          context: ErrorDescription(
              'during async initialization of module ${modules.last.name}'),
        ),
      );
    }
  }

  void _disposeOwnedScope() {
    if (!_isOwner || _scope.isDisposed) return;

    // Dispose loaded modules in reverse dependency order before disposing scope
    for (final mod in _loadedModules.reversed) {
      try {
        mod.onDispose(_scope);
        // coverage:ignore-start
      } catch (e, stack) {
        ZenLogger.logError('Error disposing module ${mod.name}', e, stack);
      }
      // coverage:ignore-end
    }
    _loadedModules = const [];

    _scope.dispose();
    ZenLogger.logDebug('🗑️ Scope disposed: ${_scope.name}');
  }

  @override
  void didUpdateWidget(ZenProvider oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Handle changes to provided scope instance.
    // We explicitly DO NOT recreate the scope if moduleBuilder changes,
    // because moduleBuilder is often passed as an anonymous closure which
    // changes reference on every build. To recreate a module-based scope,
    // developers should provide a new Key.
    if (widget.scope != oldWidget.scope) {
      _disposeOwnedScope();

      _isInitialized = false;

      if (widget.scope != null) {
        _scope = widget.scope!;
        _isOwner = false;
        _loadedModules = const [];
        _isInitialized = true;
      } else {
        _initializeScope();
      }
    }
  }

  @override
  void dispose() {
    _disposeOwnedScope();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.moduleBuilder != null && !_isInitialized) {
      return const SizedBox.shrink();
    }

    return ZenScopeProvider(
      scope: _scope,
      child: widget.child,
    );
  }
}

/// Internal InheritedWidget that provides ZenScope to the widget tree.
///
/// This is the core mechanism for hierarchical scope discovery.
/// Widgets can access their nearest ancestor scope using:
/// `context.dependOnInheritedWidgetOfExactType<ZenScopeProvider>()`.
///
/// > **Note:** Although this class is public (required for cross-file
/// > internal usage within Zenify), it is **not part of the stable
/// > public API**. Use `context.zenScope` / `context.zenScopeRequired` instead.
/// > It is intentionally hidden from all public barrel exports.
class ZenScopeProvider extends InheritedWidget {
  final ZenScope scope;

  const ZenScopeProvider({
    super.key,
    required this.scope,
    required super.child,
  });

  @override
  bool updateShouldNotify(ZenScopeProvider oldWidget) {
    return scope != oldWidget.scope;
  }
}

/// Extension methods for BuildContext to find a [ZenScope].
extension ZenScopeExtension on BuildContext {
  /// Gets the current [ZenScope] from the widget tree, or returns `null` if
  /// none is found.
  ///
  /// For optional dependencies, prefer [findInScopeOrNull] over
  /// `context.zenScope?.find<T>()`.
  ZenScope? get zenScope => ZenProvider.maybeOf(this);

  /// Gets the current [ZenScope] from the widget tree (throws
  /// [ZenScopeNotFoundException] if not found).
  ZenScope get zenScopeRequired => ZenProvider.of(this);

  /// Finds a required dependency [T] in the current [ZenScope] hierarchy,
  /// throwing if no scope exists or [T] is not registered.
  ///
  /// Pass `listen: false` in event callbacks (`onTap`, `onPressed`) or
  /// lifecycle methods (`initState`).
  T findInScope<T>({String? tag, bool listen = true}) {
    return ZenProvider.of(this, listen: listen).find<T>(tag: tag);
  }

  /// Finds an optional dependency [T] in the current [ZenScope] hierarchy,
  /// returning `null` if no scope exists or [T] is not registered.
  ///
  /// Pass `listen: false` in event callbacks (`onTap`, `onPressed`) or
  /// lifecycle methods (`initState`).
  T? findInScopeOrNull<T>({String? tag, bool listen = true}) {
    return ZenProvider.findOrNull<T>(this, tag: tag, listen: listen);
  }
}

/// Internal module for single-controller scope creation via [ZenProvider.create]
/// and [ZenProvider.scoped].
class _SingleItemModule<T extends Object> extends ZenModule {
  @override
  final String name;

  final T Function(ZenScope scope) _create;

  _SingleItemModule(this._create, this.name);

  @override
  void register(ZenScope scope) {
    final override = scope.container.findOverride<T>();
    if (override != null) {
      scope.container.markOverrideConsumed(override.overrideKey);
      override.resolvePutLazy(scope);
    } else {
      scope.put<T>(_create(scope));
    }
  }
}
