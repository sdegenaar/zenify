// lib/di/zen_di.dart
import 'package:flutter/foundation.dart' show kDebugMode;
import '../controllers/zen_controller.dart';
import '../controllers/zen_service.dart';
import '../core/zen_exception.dart';
import '../core/zen_logger.dart';
import '../core/zen_scope.dart';
import '../core/zen_module.dart';
import '../query/core/zen_query_cache.dart';
import '../query/core/zen_query_filter.dart';
import '../query/logic/zen_query.dart';
import '../query/logic/zen_mutation.dart';
import '../reactive/core/rx_batch.dart';
import '../reactive/core/rx_value.dart';
import '../reactive/utils/rx_timing.dart';
import '../testing/zen_test_mode.dart';
import 'zen_lifecycle.dart';
import 'zen_reactive.dart';
import '../query/core/zen_storage.dart';
import '../query/queue/zen_mutation_queue.dart';
import '../devtools/service_extensions.dart' show ZenServiceExtensions;
import '../widgets/builders/zen_query_consumer.dart';

/// Main Zenify API for dependency injection
///
/// Provides a clean, simple API for global dependency management.
/// For hierarchical scopes, use ZenRoute or ZenProvider directly.
class Zen {
  Zen._(); // Private constructor // coverage:ignore-line

  static final ZenLifecycleManager _lifecycleManager =
      ZenLifecycleManager.instance;

  // Root scope singleton for global dependencies
  static ZenScope? _rootScope;

  //
  // INITIALIZATION
  //

  /// Initialize Zenify - call once at app startup
  ///
  /// [storage] - Optional storage implementation for offline persistence
  /// [mutationHandlers] - Optional registry of mutation handlers for offline replay
  /// [registerDevTools] - Whether to register DevTools service extensions (default: true in debug mode)
  static Future<void> init({
    ZenStorage? storage,
    Map<String, ZenMutationHandler>? mutationHandlers,
    bool registerDevTools = true,
  }) async {
    _lifecycleManager.initLifecycleObserver();
    ZenQueryCache.instance.ensureLifecycleObserver();

    // Register handlers if provided
    if (mutationHandlers != null) {
      ZenMutationQueue.instance.registerHandlers(mutationHandlers);
    }

    // Set global storage for queries
    if (storage != null) {
      ZenQueryCache.instance.setStorage(storage);
    }

    // Initialize persistence and queue (restores state)
    await ZenMutationQueue.instance.init(storage);

    // Register DevTools extensions in debug mode
    if (registerDevTools && kDebugMode) {
      try {
        ZenServiceExtensions.registerExtensions();
        ZenLogger.logDebug('DevTools service extensions registered');
        // coverage:ignore-start
      } catch (e) {
        // Silently fail if devtools not available
        ZenLogger.logDebug('DevTools extensions not available: $e');
      }
      // coverage:ignore-end
    }

    ZenLogger.logInfo('Zen initialized');
  }

  //
  // SCOPE MANAGEMENT - Primary API
  //

  /// Create a new scope for isolated dependencies
  ///
  /// If [parent] is not provided, it defaults to [rootScope].
  ///
  /// Note: For widget-based scopes, use [ZenRoute] or [ZenProvider] instead.
  /// This method is for programmatic scope creation outside the widget tree.
  static ZenScope createScope({String? name, ZenScope? parent}) {
    final scopeName = name ?? 'Scope_${DateTime.now().millisecondsSinceEpoch}';
    return ZenScope(
      name: scopeName,
      parent: parent ?? rootScope,
    );
  }

  /// Get the root scope for global dependencies
  ///
  /// The root scope is created lazily on first access and persists
  /// for the lifetime of the application (until [reset] is called).
  static ZenScope get rootScope {
    if (_rootScope == null || _rootScope!.isDisposed) {
      _rootScope = ZenScope(name: 'RootScope');
      ZenLogger.logDebug('✨ Created root scope');
    }
    return _rootScope!;
  }

  //
  // ROOT SCOPE CONVENIENCE - Simple API for common cases
  //

  /// Register a dependency in root scope
  ///
  /// [ZenService] instances default to permanent=true.
  /// All other types default to permanent=false.
  static T put<T>(T instance, {String? tag, bool? isPermanent}) {
    // ZenService extends ZenController, so we check the marker type at the
    // call site (zen_service.dart is still importable for the type check).
    final permanent = isPermanent ?? (instance is ZenService);
    return rootScope.put<T>(
      instance,
      tag: tag,
      isPermanent: permanent,
    );
  }

  /// Register a lazy factory in root scope
  ///
  /// Creates a singleton that is instantiated only on first access.
  ///
  /// - Set [isPermanent] to true for permanent singletons (survive scope cleanup)
  /// - Set [isPermanent] to false for temporary singletons (default, cleaned up with scope)
  /// - Set [alwaysNew] to true to create fresh instance on each find() call (factory pattern)
  ///
  /// Note: Cannot set both isPermanent and alwaysNew to true
  ///
  /// Example:
  /// ```dart
  /// // Lazy singleton (created once, temporary)
  /// Zen.putLazy(() => HeavyService());
  ///
  /// // Permanent lazy singleton
  /// Zen.putLazy(() => ConfigService(), isPermanent: true);
  ///
  /// // Factory pattern (new instance each time)
  /// Zen.putLazy(() => RequestId.generate(), alwaysNew: true);
  /// ```
  static void putLazy<T>(
    T Function() factory, {
    String? tag,
    bool isPermanent = false,
    bool alwaysNew = false,
  }) {
    rootScope.putLazy<T>(
      factory,
      tag: tag,
      isPermanent: isPermanent,
      alwaysNew: alwaysNew,
    );
  }

  /// Find a dependency in root scope (throws if not found)
  static T find<T>({String? tag}) {
    final result = rootScope.find<T>(tag: tag);
    if (result == null) {
      throw ZenDependencyNotFoundException(
        typeName: T.toString(),
        scopeName: 'RootScope',
        tag: tag,
      );
    }

    return result;
  }

  /// Find a dependency in root scope (returns null if not found)
  static T? findOrNull<T>({String? tag}) {
    return rootScope.find<T>(tag: tag);
  }

  /// Check if a dependency exists in root scope
  static bool exists<T>({String? tag}) {
    return rootScope.exists<T>(tag: tag);
  }

  /// Delete a dependency from root scope
  static bool delete<T>({String? tag, bool force = false}) {
    return rootScope.delete<T>(tag: tag, force: force);
  }

  //
  // MODULE MANAGEMENT
  //

  /// Register and load modules with auto-dependency resolution
  ///
  /// Example:
  /// ```dart
  /// await Zen.registerModules([
  ///   CoreModule(),
  ///   AuthModule(),
  ///   ApiModule(),
  /// ]);
  /// ```
  static Future<void> registerModules(
    List<ZenModule> modules, {
    ZenScope? scope,
  }) async {
    final targetScope = scope ?? rootScope;
    await ZenModuleRegistry.registerModules(modules, targetScope);
  }

  /// Get a registered module by name
  static ZenModule? getModule(String name) {
    return ZenModuleRegistry.getModule(name);
  }

  /// Check if a module is registered
  static bool hasModule(String name) {
    return ZenModuleRegistry.hasModule(name);
  }

  /// Get all registered modules
  static Map<String, ZenModule> getAllModules() {
    return ZenModuleRegistry.getAllModules();
  }

  /// Set a stream to monitor network connectivity status.
  ///
  /// [ZenQuery] will listen to this stream and automatically refetch
  /// stale queries when connectivity is restored (if configured).
  ///
  /// Example with connectivity_plus:
  /// ```dart
  /// Zen.setNetworkStream(
  ///   Connectivity().onConnectivityChanged.map(
  ///     (results) => !results.contains(ConnectivityResult.none)
  ///   )
  /// );
  /// ```
  static void setNetworkStream(Stream<bool> stream) {
    // Broadcast it so multiple listeners can attach
    final broadcast = stream.isBroadcast ? stream : stream.asBroadcastStream();
    ZenQueryCache.instance.setNetworkStream(broadcast);
    ZenMutationQueue.instance.setNetworkStream(broadcast);
  }

  //
  // TESTING & CLEANUP
  //

  /// Enter test mode for easy mocking
  ///
  /// Example:
  /// ```dart
  /// Zen.testMode()
  ///   .mock<AuthService>(FakeAuthService())
  ///   .mock<ApiClient>(MockApiClient());
  /// ```
  static ZenTestMode testMode() => ZenTestMode();

  /// Complete reset - clear everything (for testing)
  ///
  /// Disposes all dependencies and resets Zenify to initial state.
  /// Call this in tearDown() of your tests.
  static void reset() {
    ZenModuleRegistry.clear();
    ZenReactiveSystem.instance.clearListeners();
    RxBatch.reset();
    RxTimingUtils.clearAllTimingData();
    _lifecycleManager.dispose();
    ZenQueryCache.instance.reset();
    ZenMutationQueue.instance.reset();
    ZenQueryConsumer.resetTracking();
    ZenController.currentParentController = null;
    ZenQuery.activeFetches.value = 0;
    ZenMutation.resetActiveCounters();

    // Dispose root scope if it exists
    if (_rootScope != null && !_rootScope!.isDisposed) {
      _rootScope!.dispose();
    }
    _rootScope = null;
    ZenScope.clearActiveScopes();

    ZenLogger.logInfo('🔄 Zen reset complete');
  }

  /// Delete all dependencies from root scope
  ///
  /// This clears all dependencies from the root scope but keeps the scope itself.
  /// For a complete reset (including scope disposal), use [reset()].
  static void deleteAll({bool force = false}) {
    rootScope.clearAll(force: force);
  }

  /// Clear the query cache
  ///
  /// Useful for testing or when you want to force refetch all queries.
  static void clearQueryCache() {
    ZenQueryCache.instance.clear();
    ZenLogger.logInfo('🗑️ Query cache cleared');
  }

  /// Shorthand for [ZenQueryCache.instance].
  ///
  /// Provides shorter, more convenient access to the query cache.
  ///
  /// Example:
  /// ```dart
  /// Zen.queryCache.setQueryData('users', (_) => users);
  /// ```
  static ZenQueryCache get queryCache => ZenQueryCache.instance;

  /// Cancel in-flight fetch requests for all active queries matching [filter].
  static void cancelQueries(ZenQueryFilter filter) {
    ZenQueryCache.instance.cancelQueries(filter);
  }

  /// Reset all active queries matching [filter] back to their initial/idle state.
  static void resetQueries(ZenQueryFilter filter) {
    ZenQueryCache.instance.resetQueries(filter);
  }

  /// Remove all queries and cache entries matching [filter] completely from the cache.
  static void removeQueries(ZenQueryFilter filter) {
    ZenQueryCache.instance.removeQueries(filter);
  }

  /// Functionally update cached data for all queries matching [filter].
  static void setQueriesData<T>(
    ZenQueryFilter filter,
    T Function(T? oldData) updater,
  ) {
    ZenQueryCache.instance.setQueriesData<T>(filter, updater);
  }

  /// Invalidate queries matching [filterOrPredicate] (mark as stale and refetch if active).
  ///
  /// Can be called with:
  /// - [ZenQueryFilter]: Invalidates all queries matching the filter criteria.
  /// - [bool Function(String key)]: Invalidates queries whose key matches the predicate.
  /// - [bool Function(ZenQuery query)]: Invalidates queries matching the query predicate.
  /// - `null` or no arguments: Invalidates ALL active queries in the cache.
  static void invalidateQueries([dynamic filterOrPredicate]) {
    ZenQueryCache.instance.invalidateQueries(filterOrPredicate);
  }

  /// Refetch all active queries matching [filterOrPredicate].
  static Future<void> refetchQueries([dynamic filterOrPredicate]) {
    return ZenQueryCache.instance.refetchQueries(filterOrPredicate);
  }

  //
  // GLOBAL QUERY & MUTATION HOOKS
  //

  /// Returns true if ANY query is currently fetching data from the network.
  ///
  /// Reactive: Reading this inside a [ZenObserver] or computed property registers
  /// a dependency and auto-rebuilds the widget whenever query fetch activity starts or stops.
  ///
  /// Example:
  /// ```dart
  /// ZenObserver(() => Zen.isFetching ? const LinearProgressIndicator() : const SizedBox.shrink())
  /// ```
  static bool get isFetching => ZenQuery.anyFetching;

  /// Returns true if ANY mutation is currently executing.
  ///
  /// Reactive: Reading this inside a [ZenObserver] or computed property registers
  /// a dependency and auto-rebuilds the widget whenever mutation activity starts or stops.
  ///
  /// Example:
  /// ```dart
  /// ZenObserver(() => Zen.isMutating ? const SavingSpinner() : const SizedBox.shrink())
  /// ```
  static bool get isMutating => ZenMutation.anyMutating;

  /// Number of currently running query fetches globally.
  ///
  /// Reactive [RxInt] that can be listened to or observed.
  static RxInt get activeFetches => ZenQuery.activeFetches;

  /// Number of currently running mutations globally.
  ///
  /// Reactive [RxInt] that can be listened to or observed.
  static RxInt get activeMutations => ZenMutation.activeMutations;
}
