import 'package:flutter/widgets.dart';
import '../../core/core.dart';
import '../../di/zen_di.dart';
import '../scope/zen_provider.dart';
import '../scope/zen_root_scope.dart';
import 'zen_loading_indicator.dart';

/// Route-scoped dependency injection widget
///
/// ZenRoute creates a new [ZenScope], initializes a [ZenModule] with its
/// transitive dependencies in topological order, and provides the scope to its
/// child widget tree via InheritedWidget.
///
/// Architecture:
/// - Automatic parent scope discovery via widget tree (InheritedWidget)
/// - Transitive module dependency resolution with cycle validation
/// - Automatic lifecycle management (init → onInit → dispose → onDispose)
/// - Clean disposal when widget is removed from tree
/// - Pure `widgets.dart` default loading/error UI (zero `material.dart` dependency)
///
/// Example:
/// ```dart
/// ZenRoute(
///   moduleBuilder: () => FeatureModule(),
///   page: FeaturePage(),
///   scopeName: 'FeatureScope', // Optional name for debugging
/// )
/// ```
///
/// The scope is automatically disposed when this widget is removed from the tree.
class ZenRoute extends StatefulWidget {
  /// Factory function that creates the module instance
  final ZenModule Function() moduleBuilder;

  /// The main content widget that will receive the initialized scope
  final Widget page;

  /// Optional name for the created scope (useful for debugging)
  final String? scopeName;

  /// Custom error handler for module initialization failures
  final Widget Function(Object error)? onError;

  /// Custom loading widget shown during module initialization
  final Widget? loadingWidget;

  /// Optional explicit parent scope (overrides automatic discovery)
  /// Use this when the widget tree structure doesn't match the logical scope hierarchy
  /// (e.g., navigating across different navigator stacks or detached routes).
  final ZenScope? parentScope;

  const ZenRoute({
    super.key,
    required this.moduleBuilder,
    required this.page,
    this.scopeName,
    this.onError,
    this.loadingWidget,
    this.parentScope,
  });

  @override
  State<ZenRoute> createState() => _ZenRouteState();
}

class _ZenRouteState extends State<ZenRoute> {
  /// The created scope instance
  ZenScope? _scope;

  /// The initialized root module instance
  ZenModule? _module;

  /// All resolved modules (dependencies + root module) in load order
  List<ZenModule> _loadedModules = const [];

  /// Whether the module is currently being initialized
  bool _isLoading = true;

  /// Any error that occurred during initialization
  Object? _error;

  /// Prevents multiple initialization attempts
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    // Only initialize once, when dependencies are available
    if (!_initialized) {
      _initialized = true;
      _initializeModule(fromRetry: false);
    }
  }

  /// Called when the ZenRoute widget is updated with a new configuration.
  ///
  /// Critical for `StatefulShellRoute` compatibility (e.g. `go_router` `goBranch`).
  @override
  void didUpdateWidget(ZenRoute oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.page, widget.page)) {
      ZenLogger.logDebug(
          '🔄 ZenRoute[${widget.scopeName}]: page updated, forcing rebuild');
      setState(() {});
    }
  }

  /// Disposes any previously created scope and its loaded modules.
  void _disposeCurrentScope() {
    final scope = _scope;
    if (scope != null && _loadedModules.isNotEmpty) {
      for (final mod in _loadedModules.reversed) {
        try {
          mod.onDispose(scope);
          ZenLogger.logDebug('🧹 Module disposed: ${mod.name}');
          // coverage:ignore-start
        } catch (e, stackTrace) {
          ZenLogger.logError(
              'Error disposing module: ${mod.name}', e, stackTrace);
        }
        // coverage:ignore-end
      }
    }
    _loadedModules = const [];

    if (scope != null && !scope.isDisposed) {
      try {
        scope.dispose();
        ZenLogger.logDebug('🗑️ Scope disposed: ${scope.name}');
        // coverage:ignore-start
      } catch (e, stackTrace) {
        ZenLogger.logError(
            'Error disposing scope: ${scope.name}', e, stackTrace);
      }
      // coverage:ignore-end
    }
    _scope = null;
  }

  /// Initializes the module and scope with comprehensive error handling.
  Future<void> _initializeModule({required bool fromRetry}) async {
    try {
      // On retry, clean up any failed/partial scope before creating a new one
      if (fromRetry) {
        _disposeCurrentScope();
        if (mounted) {
          setState(() {
            _isLoading = true;
            _error = null;
          });
        }
      }

      // Step 1: Determine scope name
      final scopeName = widget.scopeName ??
          'ZenRoute_${widget.page.runtimeType}_${widget.page.hashCode.abs()}';

      // Step 2: Auto-discover parent scope from widget tree.
      final parentFromTree = context.zenScope;
      final parentScope = widget.parentScope ??
          parentFromTree ??
          ZenRootScope.maybeOf(context)?.rootScope ??
          Zen.rootScope;

      if (widget.parentScope != null) {
        ZenLogger.logDebug(
            '🔗 Using explicit parent scope: ${widget.parentScope!.name}');
      } else if (parentFromTree != null) {
        ZenLogger.logDebug(
            '🔗 Found parent scope from widget tree: ${parentFromTree.name}');
      } else {
        ZenLogger.logDebug(
            '🔗 No parent in widget tree — using rootScope as parent');
      }

      // Step 3: Create new scope with parent
      final scope = ZenScope(name: scopeName, parent: parentScope);
      _scope = scope;

      ZenLogger.logDebug(
          '✨ Created scope: ${scope.name} with parent: ${scope.parent?.name ?? 'none'}');

      // Step 4: Create module and resolve full transitive dependency order
      final module = widget.moduleBuilder();
      _module = module;

      final loadOrder = ZenModuleRegistry.resolveDependencyOrder([module]);
      _loadedModules = loadOrder;

      // Step 5: Register all modules in topological order
      for (final mod in loadOrder) {
        ZenLogger.logDebug('📦 Registering module: ${mod.name}');
        mod.register(scope);
      }

      // Step 6: Run async onInit for all modules in topological order
      for (final mod in loadOrder) {
        if (!mounted || scope.isDisposed) return;
        await mod.onInit(scope);
        if (!mounted || scope.isDisposed) return;
        ZenLogger.logDebug('✅ Initialized module: ${mod.name}');
      }

      // Step 7: Update UI to show success
      if (mounted && !scope.isDisposed) {
        setState(() {
          _isLoading = false;
          _error = null;
        });
      }
    } catch (e, stackTrace) {
      ZenLogger.logError(
          'Error initializing ZenRoute: ${widget.scopeName}', e, stackTrace);

      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = e;
        });
      }
    }
  }

  @override
  void dispose() {
    _disposeCurrentScope();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Handle loading state
    if (_isLoading) {
      return widget.loadingWidget ?? _buildDefaultLoadingWidget(context);
    }

    // Handle error state
    if (_error != null) {
      if (widget.onError != null) {
        return widget.onError!(_error!);
      }
      return _buildDefaultErrorWidget(context);
    }

    // Success state - provide scope to child widget via InheritedWidget
    return ZenScopeProvider(
      scope: _scope!,
      child: widget.page,
    );
  }

  /// Wraps route-level fallbacks with a brightness-adaptive opaque background,
  /// clean [DefaultTextStyle], and [SafeArea] so top-level routes render
  /// cleanly without a Material [Scaffold].
  Widget _wrapRouteFallback(BuildContext context, Widget child) {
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
          child: Center(child: child),
        ),
      ),
    );
  }

  /// Builds a Material-free default loading widget
  Widget _buildDefaultLoadingWidget(BuildContext context) {
    return _wrapRouteFallback(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ZenLoadingIndicator(),
          const SizedBox(height: 16),
          Text(
            'Loading ${widget.scopeName ?? _module?.name ?? 'Module'}...',
            style: const TextStyle(color: Color(0xFF9E9E9E)),
          ),
        ],
      ),
    );
  }

  /// Builds a Material-free default error widget with retry support
  Widget _buildDefaultErrorWidget(BuildContext context) {
    return _wrapRouteFallback(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: const Color(0xFFE53935),
              borderRadius: BorderRadius.circular(28),
            ),
            child: const Center(
              child: Text(
                '!',
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFFFFFFF),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Failed to load module',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              _error.toString(),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF9E9E9E)),
            ),
          ),
          const SizedBox(height: 16),
          Semantics(
            button: true,
            label: 'Retry',
            child: GestureDetector(
              onTap: () => _initializeModule(fromRetry: true),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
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
    );
  }
}
