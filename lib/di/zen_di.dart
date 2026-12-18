// lib/di/zen_di.dart
import '../controllers/zen_controller.dart';
import '../core/zen_container.dart';
import '../core/zen_logger.dart';
import '../core/zen_scope.dart';
import '../core/zen_module.dart';
import '../query/core/zen_query_cache.dart';
import '../query/core/zen_query_filter.dart';
import '../query/core/zen_storage.dart';
import '../query/queue/zen_mutation_queue.dart';
import '../reactive/core/rx_batch.dart';
import '../reactive/core/rx_value.dart';
import '../reactive/utils/rx_timing.dart';
import '../testing/zen_test_mode.dart';

/// Main static Zenify API for dependency injection and async query orchestration.
///
/// Thin facade over [ZenContainer.global]. For isolated widget tests or
/// multi-root Flutter apps, instantiate [ZenContainer] directly or wrap your
/// tree in `ZenRootScope`.
class Zen {
  Zen._(); // Private constructor // coverage:ignore-line

  /// The underlying global [ZenContainer] backing all static `Zen.*` calls.
  static ZenContainer get container => ZenContainer.global;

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
  }) =>
      ZenContainer.global.init(
        storage: storage,
        mutationHandlers: mutationHandlers,
        registerDevTools: registerDevTools,
      );

  //
  // SCOPE MANAGEMENT - Primary API
  //

  /// Create a new scope for isolated dependencies.
  ///
  /// If [parent] is not provided, it defaults to [rootScope].
  static ZenScope createScope({String? name, ZenScope? parent}) =>
      ZenContainer.global.createScope(name: name, parent: parent);

  /// Get the global root scope (lazily created on first access).
  static ZenScope get rootScope => ZenContainer.global.rootScope;

  //
  // ROOT SCOPE CONVENIENCE
  //

  /// Register a dependency in root scope.
  ///
  /// `ZenService` instances default to `isPermanent = true`.
  static T put<T>(T instance, {String? tag, bool? isPermanent}) =>
      ZenContainer.global.put<T>(instance, tag: tag, isPermanent: isPermanent);

  /// Register a lazy factory in root scope.
  static void putLazy<T>(
    T Function() factory, {
    String? tag,
    bool isPermanent = false,
    bool alwaysNew = false,
  }) =>
      ZenContainer.global.putLazy<T>(
        factory,
        tag: tag,
        isPermanent: isPermanent,
        alwaysNew: alwaysNew,
      );

  /// Find a dependency in root scope (throws [ZenDependencyNotFoundException] if missing).
  static T find<T>({String? tag}) => ZenContainer.global.find<T>(tag: tag);

  /// Find a dependency in root scope (returns `null` if not found).
  static T? findOrNull<T>({String? tag}) =>
      ZenContainer.global.findOrNull<T>(tag: tag);

  /// Check if a dependency exists in root scope.
  static bool exists<T>({String? tag}) =>
      ZenContainer.global.exists<T>(tag: tag);

  /// Delete a dependency from root scope.
  static bool delete<T>({String? tag, bool force = false}) =>
      ZenContainer.global.delete<T>(tag: tag, force: force);

  //
  // MODULE MANAGEMENT
  //

  /// Register and load modules with auto-dependency resolution.
  static Future<void> registerModules(
    List<ZenModule> modules, {
    ZenScope? scope,
  }) =>
      (scope?.container ?? ZenContainer.global)
          .registerModules(modules, scope: scope);

  /// Get a registered module by name.
  static ZenModule? getModule(String name) =>
      ZenContainer.global.getModule(name);

  /// Check if a module is registered.
  static bool hasModule(String name) => ZenContainer.global.hasModule(name);

  /// Get all registered modules.
  static Map<String, ZenModule> getAllModules() =>
      ZenContainer.global.getAllModules();

  /// Set a stream to monitor network connectivity status.
  static void setNetworkStream(Stream<bool> stream) =>
      ZenContainer.global.setNetworkStream(stream);

  //
  // TESTING & CLEANUP
  //

  /// Enter test mode for easy mocking on [ZenContainer.global].
  static ZenTestMode testMode() => ZenTestMode();

  /// Complete reset - clear everything (for testing).
  ///
  /// Disposes all dependencies in [ZenContainer.global] and resets isolate-level
  /// reactive batch/timing state.
  static void reset() {
    RxBatch.reset();
    RxTimingUtils.clearAllTimingData();
    ZenController.currentParentController = null;
    ZenContainer.global.reset();

    ZenLogger.logInfo('🔄 Zen reset complete');
  }

  /// Delete all dependencies from root scope.
  static void deleteAll({bool force = false}) =>
      ZenContainer.global.deleteAll(force: force);

  /// Clear the query cache.
  static void clearQueryCache() => ZenContainer.global.clearQueryCache();

  /// Shorthand for [ZenContainer.global.queryCache].
  static ZenQueryCache get queryCache => ZenContainer.global.queryCache;

  /// Cancel in-flight fetch requests for all active queries matching [filter].
  static void cancelQueries(ZenQueryFilter filter) =>
      ZenContainer.global.cancelQueries(filter);

  /// Reset all active queries matching [filter] back to their initial/idle state.
  static void resetQueries(ZenQueryFilter filter) =>
      ZenContainer.global.resetQueries(filter);

  /// Remove all queries and cache entries matching [filter] completely from the cache.
  static void removeQueries(ZenQueryFilter filter) =>
      ZenContainer.global.removeQueries(filter);

  /// Functionally update cached data for all queries matching [filter].
  static void setQueriesData<T>(
    ZenQueryFilter filter,
    T Function(T? oldData) updater,
  ) =>
      ZenContainer.global.setQueriesData<T>(filter, updater);

  /// Invalidate queries matching [filterOrPredicate] (mark as stale and refetch if active).
  static void invalidateQueries([dynamic filterOrPredicate]) =>
      ZenContainer.global.invalidateQueries(filterOrPredicate);

  /// Refetch all active queries matching [filterOrPredicate].
  static Future<void> refetchQueries([dynamic filterOrPredicate]) =>
      ZenContainer.global.refetchQueries(filterOrPredicate);

  /// Fetch and cache data for [queryKey] on [ZenContainer.global], returning
  /// cached data if still fresh (unless [force] is `true`). Rethrows errors.
  static Future<T> fetchQuery<T>({
    required Object queryKey,
    required Future<T> Function() fetcher,
    Duration? staleTime,
    Duration? cacheTime,
    bool force = false,
  }) =>
      ZenContainer.global.fetchQuery<T>(
        queryKey: queryKey,
        fetcher: fetcher,
        staleTime: staleTime,
        cacheTime: cacheTime,
        force: force,
      );

  /// Return non-expired cached data for [queryKey] immediately (optionally
  /// revalidating in the background when [revalidateIfStale] is `true`), or
  /// fetch and cache it via [fetchQuery].
  static Future<T> ensureQueryData<T>({
    required Object queryKey,
    required Future<T> Function() fetcher,
    Duration? staleTime,
    Duration? cacheTime,
    bool revalidateIfStale = false,
  }) =>
      ZenContainer.global.ensureQueryData<T>(
        queryKey: queryKey,
        fetcher: fetcher,
        staleTime: staleTime,
        cacheTime: cacheTime,
        revalidateIfStale: revalidateIfStale,
      );

  //
  // GLOBAL QUERY & MUTATION HOOKS
  //

  /// Reactive: `true` if ANY query in [ZenContainer.global] is currently fetching.
  static bool get isFetching => ZenContainer.global.isFetching;

  /// Reactive: `true` if ANY mutation in [ZenContainer.global] is currently executing.
  static bool get isMutating => ZenContainer.global.isMutating;

  /// Reactive count of currently running query fetches in [ZenContainer.global].
  static RxInt get activeFetches => ZenContainer.global.activeFetches;

  /// Reactive count of currently running mutations in [ZenContainer.global].
  static RxInt get activeMutations => ZenContainer.global.activeMutations;
}
