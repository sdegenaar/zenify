// lib/core/zen_container.dart
import 'package:flutter/foundation.dart' show kDebugMode;
import '../controllers/zen_service.dart';
import '../devtools/service_extensions.dart' show ZenServiceExtensions;
import '../di/zen_lifecycle.dart';
import '../query/core/zen_query_cache.dart';
import '../query/core/zen_query_config.dart';
import '../query/core/zen_query_filter.dart';
import '../query/core/zen_storage.dart';
import '../query/logic/zen_mutation.dart';
import '../query/logic/zen_query.dart';
import '../query/logic/zen_stream_query.dart';
import '../query/queue/zen_mutation_queue.dart';
import '../reactive/core/rx_value.dart';
import '../testing/zen_test_mode.dart';
import 'zen_container_observer.dart';
import 'zen_logger.dart';
import 'zen_module.dart';
import 'zen_override.dart';
import 'zen_scope.dart';

/// Instantiable isolation boundary for all Zenify runtime state.
///
/// Each [ZenContainer] owns its own:
/// - Root [ZenScope] and active child scope registry
/// - Loaded [ZenModule] registry
/// - [ZenQueryCache] (memory cache, tags, network stream, storage)
/// - [ZenMutationQueue] (offline FIFO replay & dead-letter queue)
/// - [ZenLifecycleManager] (app lifecycle observer & controller forwarding)
/// - Reactive global counters ([activeFetches], [activeMutations], per-key mutation tracking)
/// - `ZenQueryConsumer` refcount & ownership tables
/// - Optional [ZenOverride] table and [ZenContainerObserver] hooks
///
/// Use [ZenContainer] directly in pure Dart tests or pass it to `ZenRootScope`
/// for zero-boilerplate isolated widget tests and multi-root Flutter apps.
/// The static `Zen.*` API is a thin facade over [ZenContainer.global].
class ZenContainer {
  static int _idCounter = 0;

  /// Registry of live containers (for DevTools aggregation).
  /// Uses [WeakReference] so the registry itself never retains containers;
  /// always call [dispose] (automatic with `ZenRootScope`) to release
  /// `WidgetsBinding` lifecycle observers.
  static final List<WeakReference<ZenContainer>> _activeContainers = [];

  static final ZenContainer _global = ZenContainer._createGlobal();

  /// The default global container backing the static `Zen.*` facade.
  static ZenContainer get global => _global;

  /// Returns all currently active containers for DevTools inspection.
  ///
  /// When no custom containers exist, returns `[ZenContainer.global]`.
  /// When custom containers exist (e.g. via `ZenRootScope`), returns all live
  /// custom containers and includes [global] only if it has live activity.
  static List<ZenContainer> get activeContainers {
    _pruneDeadContainers();
    final custom = <ZenContainer>[];
    for (final ref in _activeContainers) {
      final target = ref.target;
      if (target != null && !target.isDisposed && !identical(target, _global)) {
        custom.add(target);
      }
    }
    if (custom.isEmpty) {
      return [_global];
    }
    if (_global._hasActivity) {
      return [_global, ...custom];
    }
    return custom;
  }

  static void _pruneDeadContainers() {
    _activeContainers.removeWhere((ref) {
      final target = ref.target;
      return target == null || target.isDisposed;
    });
  }

  /// Unique container identifier.
  final String id;

  /// Human-readable container name (for debugging and DevTools).
  final String name;

  /// Optional name for this container's [rootScope].
  final String _rootScopeName;

  bool _isDisposed = false;

  ZenScope? _rootScope;
  final Set<ZenScope> _activeScopes = {};
  final Map<String, ZenModule> _modules = {};
  final Map<String, ZenOverride> _overrides = {};
  final Set<String> _consumedOverrides = {};
  final List<ZenContainerObserver> _observers = [];

  /// Lifecycle manager scoped exclusively to this container (exposed via [ZenContainerInternal]).
  late final ZenLifecycleManager _lifecycleManager =
      ZenLifecycleManager(container: this);

  /// Query cache scoped exclusively to this container.
  late final ZenQueryCache queryCache = ZenQueryCache(container: this);

  /// Offline mutation queue scoped exclusively to this container.
  late final ZenMutationQueue mutationQueue =
      ZenMutationQueue(queryCache: queryCache);

  /// Number of currently running query fetches in this container.
  final RxInt activeFetches = RxInt(0);

  /// Number of currently running mutations in this container.
  final RxInt activeMutations = RxInt(0);

  /// Per-key active mutation counters for fine-grained reactivity.
  final Map<String, RxInt> _activeMutationsByKey = {};

  /// Reference counts for `ZenQueryConsumer`-managed queries in this container.
  final Map<String, int> _consumerRefCounts = {};

  /// Queries created internally by `ZenQueryConsumer` instances in this container.
  final Set<ZenQuery> _consumerCreatedQueries = {};

  /// Creates a new isolated [ZenContainer].
  ///
  /// - [overrides]: Dependency overrides that take precedence over `put`/`putLazy`
  ///   registrations across this container's root and child scopes.
  /// - [observers]: Structured lifecycle and error observers attached immediately.
  ZenContainer({
    String? name,
    String? id,
    String rootScopeName = 'RootScope',
    List<ZenOverride> overrides = const [],
    List<ZenContainerObserver> observers = const [],
  })  : name = name ?? 'ZenContainer',
        id = id ?? 'container-${++_idCounter}',
        _rootScopeName = rootScopeName {
    _observers.addAll(observers);
    for (final override in overrides) {
      _overrides[override.overrideKey] = override;
    }
    _pruneDeadContainers();
    _activeContainers.add(WeakReference(this));
  }

  ZenContainer._createGlobal()
      : name = 'Global',
        id = 'container-global',
        _rootScopeName = 'RootScope';

  /// Whether this container has been permanently disposed.
  bool get isDisposed => _isDisposed;

  /// Whether this container has any live scopes, modules, queries, or mutations.
  bool get _hasActivity =>
      (_rootScope != null && !_rootScope!.isDisposed) ||
      _activeScopes.isNotEmpty ||
      _modules.isNotEmpty ||
      queryCache.queries.isNotEmpty ||
      queryCache.getAllStreamQueries().isNotEmpty ||
      mutationQueue.pendingCount > 0 ||
      activeFetches.value > 0 ||
      activeMutations.value > 0;

  // ============================================================================
  // INITIALIZATION
  // ============================================================================

  /// Initialize this container's lifecycle observer, storage, offline mutation
  /// queue, network stream, and optional DevTools service extensions.
  Future<void> init({
    ZenStorage? storage,
    Map<String, ZenMutationHandler>? mutationHandlers,
    Stream<bool>? networkStream,
    bool registerDevTools = true,
  }) async {
    configureSync(
      storage: storage,
      mutationHandlers: mutationHandlers,
      networkStream: networkStream,
    );
    await initAsync(
      storage: storage,
      registerDevTools: registerDevTools,
    );
  }

  void _checkNotDisposed(String operation) {
    if (_isDisposed) {
      throw StateError(
        'Cannot perform "$operation" on disposed ZenContainer ($name).',
      );
    }
  }

  // ============================================================================
  // OVERRIDES & OBSERVERS
  // ============================================================================

  /// Whether any dependency overrides are registered on this container.
  bool get hasOverrides => _overrides.isNotEmpty;

  /// Whether a specific override exists for type [T] and optional [tag].
  bool hasOverride<T>({String? tag}) {
    if (_overrides.isEmpty) return false;
    final key = tag != null ? '${T.toString()}:$tag' : T.toString();
    return _overrides.containsKey(key);
  }

  /// Look up a typed [ZenOverride] for type [T] and optional [tag].
  ZenOverride<T>? findOverride<T>({String? tag}) {
    if (_overrides.isEmpty) return null;
    final key = tag != null ? '${T.toString()}:$tag' : T.toString();
    final entry = _overrides[key];
    return entry is ZenOverride<T> ? entry : null;
  }

  /// Unmodifiable list of all [ZenOverride]s registered on this container.
  List<ZenOverride> get overrides => List.unmodifiable(_overrides.values);

  /// Overrides registered on this container that have neither intercepted a
  /// `put`/`putLazy` registration nor been resolved via `find`/`findOrNull` yet.
  ///
  /// Useful as an opt-in assertion in strict unit/widget tests to catch
  /// misconfigured or dead overrides.
  List<ZenOverride> get unusedOverrides => List.unmodifiable(
        _overrides.entries
            .where((e) => !_consumedOverrides.contains(e.key))
            .map((e) => e.value),
      );

  /// Register an observer to receive lifecycle and error events from this container.
  void addObserver(ZenContainerObserver observer) {
    _checkNotDisposed('addObserver');
    if (!_observers.contains(observer)) {
      _observers.add(observer);
    }
  }

  /// Remove a previously added observer.
  void removeObserver(ZenContainerObserver observer) {
    _observers.remove(observer);
  }

  /// Unmodifiable list of observers currently attached to this container.
  List<ZenContainerObserver> get observers => List.unmodifiable(_observers);

  // ============================================================================
  // SCOPE MANAGEMENT
  // ============================================================================

  /// Get this container's root scope (lazily created on first access).
  ZenScope get rootScope {
    _checkNotDisposed('rootScope');
    if (_rootScope == null || _rootScope!.isDisposed) {
      final scope = ZenScope(name: _rootScopeName, container: this);
      _rootScope = scope;
      for (final override in _overrides.values) {
        override.registerDirect(scope);
      }
      ZenLogger.logDebug('✨ Created root scope for container $name');
    }
    return _rootScope!;
  }

  /// Create a new scope inside this container.
  ///
  /// Defaults [parent] to [rootScope].
  ZenScope createScope({String? name, ZenScope? parent}) {
    _checkNotDisposed('createScope');
    final scopeName = name ?? 'Scope_${DateTime.now().millisecondsSinceEpoch}';
    return ZenScope(
      name: scopeName,
      parent: parent ?? rootScope,
      container: this,
    );
  }

  /// All currently active (non-disposed) scopes tracked by this container.
  List<ZenScope> get activeScopes =>
      List.unmodifiable(_activeScopes.where((s) => !s.isDisposed));

  /// Collects all live scopes reachable from [rootScope] as well as standalone
  /// active scopes belonging to this container.
  List<ZenScope> get allScopes {
    final scopes = <ZenScope>[];
    if (!_isDisposed) {
      _collectScopesRecursively(rootScope, scopes);
      for (final scope in activeScopes) {
        _collectScopesRecursively(scope, scopes);
      }
    }
    return scopes;
  }

  static void _collectScopesRecursively(
    ZenScope scope,
    List<ZenScope> collection,
  ) {
    if (!collection.contains(scope)) {
      collection.add(scope);
      for (final child in scope.childScopes) {
        _collectScopesRecursively(child, collection);
      }
    }
  }

  /// Clears tracked active scopes on this container.
  void clearActiveScopes() {
    _activeScopes.clear();
  }

  // ============================================================================
  // ROOT SCOPE DI CONVENIENCE
  // ============================================================================

  /// Register a dependency in this container's [rootScope].
  T put<T>(T instance, {String? tag, bool? isPermanent}) {
    final permanent = isPermanent ?? (instance is ZenService);
    return rootScope.put<T>(instance, tag: tag, isPermanent: permanent);
  }

  /// Register a lazy factory in this container's [rootScope].
  void putLazy<T>(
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

  /// Find a dependency in this container's [rootScope] (throws if not found).
  T find<T>({String? tag}) => rootScope.find<T>(tag: tag);

  /// Find a dependency in this container's [rootScope], or `null` if not found.
  T? findOrNull<T>({String? tag}) => rootScope.findOrNull<T>(tag: tag);

  /// Check if a dependency exists in this container's [rootScope].
  bool exists<T>({String? tag}) => rootScope.exists<T>(tag: tag);

  /// Delete a dependency from this container's [rootScope].
  bool delete<T>({String? tag, bool force = false}) =>
      rootScope.delete<T>(tag: tag, force: force);

  /// Delete all dependencies from this container's [rootScope].
  void deleteAll({bool force = false}) {
    rootScope.clearAll(force: force);
  }

  // ============================================================================
  // MODULE MANAGEMENT
  // ============================================================================

  /// Register and initialize [modules] in topological dependency order inside
  /// [scope] (defaults to [rootScope]).
  Future<void> registerModules(
    List<ZenModule> modules, {
    ZenScope? scope,
  }) async {
    _checkNotDisposed('registerModules');
    if (modules.isEmpty) return;

    final targetScope = scope ?? rootScope;
    final loadOrder = ZenModuleRegistry.resolveDependencyOrder(modules);

    ZenLogger.logInfo(
        'Loading ${loadOrder.length} modules: ${loadOrder.map((m) => m.name).join(' → ')}');

    for (final module in loadOrder) {
      if (_modules.containsKey(module.name)) {
        ZenLogger.logDebug('⏭️  Skipped (already loaded): ${module.name}');
        continue;
      }

      module.register(targetScope);
      await module.onInit(targetScope);
      _modules[module.name] = module;

      ZenLogger.logInfo('✅ Loaded: ${module.name}');
    }

    ZenLogger.logInfo('✅ All ${loadOrder.length} modules loaded successfully');
  }

  /// Get a registered module by [name] in this container.
  ZenModule? getModule(String name) => _modules[name];

  /// Check if a module with [name] is registered in this container.
  bool hasModule(String name) => _modules.containsKey(name);

  /// Get all registered modules in this container.
  Map<String, ZenModule> getAllModules() => Map.unmodifiable(_modules);

  /// Clear loaded module tracking on this container.
  void clearModules() {
    _modules.clear();
    ZenLogger.logInfo('Cleared module registry');
  }

  // ============================================================================
  // NETWORK, QUERY CACHE & GLOBAL HOOKS
  // ============================================================================

  /// Monitor network connectivity for this container's [queryCache] and [mutationQueue].
  void setNetworkStream(Stream<bool> stream) {
    _checkNotDisposed('setNetworkStream');
    final broadcast = stream.isBroadcast ? stream : stream.asBroadcastStream();
    queryCache.setNetworkStream(broadcast);
    mutationQueue.setNetworkStream(broadcast);
  }

  /// Clear this container's [queryCache].
  void clearQueryCache() {
    queryCache.clear();
    ZenLogger.logInfo('🗑️ Query cache cleared');
  }

  /// Cancel in-flight fetches for active queries matching [filter].
  void cancelQueries(ZenQueryFilter filter) => queryCache.cancelQueries(filter);

  /// Reset active queries matching [filter] back to idle state.
  void resetQueries(ZenQueryFilter filter) => queryCache.resetQueries(filter);

  /// Remove queries and cache entries matching [filter].
  void removeQueries(ZenQueryFilter filter) => queryCache.removeQueries(filter);

  /// Functionally update cached data for all queries matching [filter].
  void setQueriesData<T>(
    ZenQueryFilter filter,
    T Function(T? oldData) updater,
  ) =>
      queryCache.setQueriesData<T>(filter, updater);

  /// Invalidate queries matching [filterOrPredicate] (or all if omitted).
  void invalidateQueries([dynamic filterOrPredicate]) =>
      queryCache.invalidateQueries(filterOrPredicate);

  /// Refetch active queries matching [filterOrPredicate] (or all if omitted).
  Future<void> refetchQueries([dynamic filterOrPredicate]) =>
      queryCache.refetchQueries(filterOrPredicate);

  /// Fetch and cache data for [queryKey], returning cached data if still fresh
  /// (unless [force] is `true`). Rethrows errors on failure.
  Future<T> fetchQuery<T>({
    required Object queryKey,
    required Future<T> Function() fetcher,
    Duration? staleTime,
    Duration? cacheTime,
    bool force = false,
  }) =>
      queryCache.fetchQuery<T>(
        queryKey: queryKey,
        fetcher: fetcher,
        staleTime: staleTime,
        cacheTime: cacheTime,
        force: force,
      );

  /// Return non-expired cached data for [queryKey] immediately (optionally
  /// revalidating in the background when [revalidateIfStale] is `true`), or
  /// fetch and cache it via [fetchQuery].
  Future<T> ensureQueryData<T>({
    required Object queryKey,
    required Future<T> Function() fetcher,
    Duration? staleTime,
    Duration? cacheTime,
    bool revalidateIfStale = false,
  }) =>
      queryCache.ensureQueryData<T>(
        queryKey: queryKey,
        fetcher: fetcher,
        staleTime: staleTime,
        cacheTime: cacheTime,
        revalidateIfStale: revalidateIfStale,
      );

  /// Reactive: `true` if any query in this container is currently fetching.
  bool get isFetching => activeFetches.value > 0;

  /// Reactive: `true` if any mutation in this container is currently running.
  bool get isMutating => activeMutations.value > 0;

  /// Reactive: `true` if a mutation with [mutationKey] is currently running.
  bool isMutatingKey(String mutationKey) =>
      mutationCounterForKey(mutationKey).value > 0;

  /// Reactive: count of currently running mutations with [mutationKey].
  int activeMutationsForKey(String mutationKey) =>
      mutationCounterForKey(mutationKey).value;

  /// Reset active fetch & mutation counters on this container.
  void resetActiveCounters() {
    activeFetches.value = 0;
    activeMutations.value = 0;
    for (final counter in _activeMutationsByKey.values) {
      counter.value = 0;
      counter.dispose();
    }
    _activeMutationsByKey.clear();
  }

  // ============================================================================
  // TESTING, RESET & DISPOSAL
  // ============================================================================

  /// Enter test mode scoped to this container.
  ZenTestMode testMode() => ZenTestMode.forContainer(this);

  /// Reset all runtime state on this container while keeping it reusable.
  void reset() {
    _modules.clear();
    _consumedOverrides.clear();
    _lifecycleManager.dispose();
    queryCache.reset();
    mutationQueue.reset();
    resetConsumerTracking();
    resetActiveCounters();

    if (_rootScope != null && !_rootScope!.isDisposed) {
      _rootScope!.dispose();
    }
    _rootScope = null;

    // Dispose any standalone scopes owned by this container
    for (final scope in List<ZenScope>.of(_activeScopes)) {
      if (!scope.isDisposed) {
        scope.dispose();
      }
    }
    _activeScopes.clear();

    if (identical(this, _global)) {
      _overrides.clear();
      _observers.clear();
    }
  }

  /// Permanently dispose this container and all owned scopes, caches, queues,
  /// and lifecycle observers.
  ///
  /// Calling [dispose] on [ZenContainer.global] performs [reset] instead so the
  /// global static facade remains usable.
  void dispose() {
    if (identical(this, _global)) {
      reset();
      return;
    }
    if (_isDisposed) return;

    reset();
    activeFetches.dispose();
    activeMutations.dispose();
    _overrides.clear();
    _consumedOverrides.clear();
    _observers.clear();
    _isDisposed = true;

    _activeContainers.removeWhere((ref) {
      final target = ref.target;
      return target == null || identical(target, this);
    });
  }
}

/// Internal plumbing hooks for [ZenContainer], used across `package:zenify`.
/// Hidden from public barrel exports (`zenify.dart` and `core.dart`).
extension ZenContainerInternal on ZenContainer {
  /// Lifecycle manager scoped exclusively to this container.
  ZenLifecycleManager get lifecycleManager => _lifecycleManager;

  /// Synchronously wire lifecycle observers, storage, mutation handlers, and
  /// network connectivity onto this container.
  void configureSync({
    ZenStorage? storage,
    Map<String, ZenMutationHandler>? mutationHandlers,
    Stream<bool>? networkStream,
  }) {
    _checkNotDisposed('init');

    _lifecycleManager.initLifecycleObserver();
    queryCache.ensureLifecycleObserver();

    if (mutationHandlers != null) {
      mutationQueue.registerHandlers(mutationHandlers);
    }

    if (storage != null) {
      queryCache.setStorage(storage);
    }

    if (networkStream != null) {
      setNetworkStream(networkStream);
    }
  }

  /// Complete asynchronous container startup (offline mutation queue hydration
  /// and debug DevTools service extension registration).
  Future<void> initAsync({
    ZenStorage? storage,
    bool registerDevTools = true,
  }) async {
    _checkNotDisposed('init');

    await mutationQueue.init(storage);

    if (registerDevTools && kDebugMode) {
      try {
        ZenServiceExtensions.registerExtensions();
        ZenLogger.logDebug('DevTools service extensions registered');
        // coverage:ignore-start
      } catch (e) {
        ZenLogger.logDebug('DevTools extensions not available: $e');
      }
      // coverage:ignore-end
    }

    ZenLogger.logInfo('ZenContainer ($name) initialized');
  }

  /// Record a [module] registered directly on this container (used by `ZenRootScope`).
  void trackModule(ZenModule module) {
    _modules[module.name] = module;
  }

  /// Mark an override key as consumed by interception or lookup.
  void markOverrideConsumed(String overrideKey) {
    _consumedOverrides.add(overrideKey);
  }

  /// Whether [overrideKey] has intercepted a registration or been resolved.
  bool isOverrideConsumed(String overrideKey) =>
      _consumedOverrides.contains(overrideKey);

  /// In debug mode, warn when [instance] is registered under a concrete subtype
  /// while a supertype override with matching [tag] exists on this container.
  void checkSupertypeOverrideMismatch(
    Type registeredType,
    Object? instance, {
    String? tag,
  }) {
    if (!kDebugMode || _overrides.isEmpty || instance == null) return;
    for (final override in _overrides.values) {
      if (override.tag == tag &&
          override.targetType != registeredType &&
          override.matchesSupertypeOf(instance)) {
        ZenLogger.logWarning(
          'ZenOverride mismatch in container "$name": registered $registeredType'
          '${tag != null ? ' (tag: $tag)' : ''}, which implements overridden '
          'type ${override.targetType}. Did you mean '
          'scope.put<${override.targetType}>(...)?',
        );
      }
    }
  }

  /// Internal scope registration hook called by [ZenScope].
  void registerScope(ZenScope scope) {
    _activeScopes.add(scope);
    notifyScopeCreated(scope);
  }

  /// Internal scope unregistration hook called by [ZenScope.dispose].
  void unregisterScope(ZenScope scope) {
    _activeScopes.remove(scope);
    notifyScopeDisposed(scope);
  }

  void notifyScopeCreated(ZenScope scope) {
    if (_observers.isEmpty) return;
    for (final observer in List<ZenContainerObserver>.of(_observers)) {
      try {
        observer.onScopeCreated(scope);
      } catch (e, s) {
        ZenLogger.logError(
            'Error in ZenContainerObserver.onScopeCreated', e, s);
      }
    }
  }

  void notifyScopeDisposed(ZenScope scope) {
    if (_observers.isEmpty) return;
    for (final observer in List<ZenContainerObserver>.of(_observers)) {
      try {
        observer.onScopeDisposed(scope);
      } catch (e, s) {
        ZenLogger.logError(
            'Error in ZenContainerObserver.onScopeDisposed', e, s);
      }
    }
  }

  void notifyDependencyRegistered(
    ZenScope scope,
    Type type,
    Object? instance, {
    String? tag,
  }) {
    if (_observers.isEmpty) return;
    for (final observer in List<ZenContainerObserver>.of(_observers)) {
      try {
        observer.onDependencyRegistered(scope, type, instance, tag: tag);
      } catch (e, s) {
        ZenLogger.logError(
            'Error in ZenContainerObserver.onDependencyRegistered', e, s);
      }
    }
  }

  void notifyDependencyDeleted(
    ZenScope scope,
    Type type, {
    String? tag,
  }) {
    if (_observers.isEmpty) return;
    for (final observer in List<ZenContainerObserver>.of(_observers)) {
      try {
        observer.onDependencyDeleted(scope, type, tag: tag);
      } catch (e, s) {
        ZenLogger.logError(
            'Error in ZenContainerObserver.onDependencyDeleted', e, s);
      }
    }
  }

  void notifyQueryError(ZenQuery query, Object error, StackTrace stackTrace) {
    if (_observers.isEmpty) return;
    for (final observer in List<ZenContainerObserver>.of(_observers)) {
      try {
        observer.onQueryError(query, error, stackTrace);
      } catch (e, s) {
        ZenLogger.logError('Error in ZenContainerObserver.onQueryError', e, s);
      }
    }
  }

  void notifyStreamQueryError(
    ZenStreamQuery query,
    Object error,
    StackTrace stackTrace,
  ) {
    if (_observers.isEmpty) return;
    for (final observer in List<ZenContainerObserver>.of(_observers)) {
      try {
        observer.onStreamQueryError(query, error, stackTrace);
      } catch (e, s) {
        ZenLogger.logError(
            'Error in ZenContainerObserver.onStreamQueryError', e, s);
      }
    }
  }

  void notifyMutationError(
    ZenMutation mutation,
    Object error,
    StackTrace stackTrace,
  ) {
    if (_observers.isEmpty) return;
    for (final observer in List<ZenContainerObserver>.of(_observers)) {
      try {
        observer.onMutationError(mutation, error, stackTrace);
      } catch (e, s) {
        ZenLogger.logError(
            'Error in ZenContainerObserver.onMutationError', e, s);
      }
    }
  }

  /// Internal reactive counter for mutations with [mutationKey].
  RxInt mutationCounterForKey(String mutationKey) =>
      _activeMutationsByKey.putIfAbsent(mutationKey, () => RxInt(0));

  /// Safely decrement [activeFetches], guarding against disposal and reset underflow.
  void decrementActiveFetches() {
    if (_isDisposed || activeFetches.isDisposed) return;
    final next = activeFetches.value - 1;
    activeFetches.value = next > 0 ? next : 0;
  }

  /// Safely decrement [activeMutations] (and optional per-key counter),
  /// guarding against disposal and reset underflow.
  void decrementActiveMutations([RxInt? keyCounter]) {
    if (_isDisposed || activeMutations.isDisposed) return;
    final next = activeMutations.value - 1;
    activeMutations.value = next > 0 ? next : 0;
    if (keyCounter != null && !keyCounter.isDisposed) {
      final nextKey = keyCounter.value - 1;
      keyCounter.value = nextKey > 0 ? nextKey : 0;
    }
  }

  /// Acquire or share a consumer-managed [ZenQuery] in this container.
  ZenQuery<T> acquireConsumerQuery<T>({
    required Object queryKey,
    required String normalizedKey,
    required ZenQueryFetcher<T> fetcher,
    ZenQueryConfig<T>? config,
    T? initialData,
    List<String>? tags,
  }) {
    final existing = queryCache.getQuery<T>(normalizedKey);
    if (existing != null && !existing.isDisposed) {
      _consumerRefCounts[normalizedKey] =
          (_consumerRefCounts[normalizedKey] ?? 0) + 1;
      return existing;
    }

    final query = ZenQuery<T>(
      queryKey: queryKey,
      fetcher: fetcher,
      config: config,
      initialData: initialData,
      registerInCache: true,
      tags: tags,
      container: this,
    );
    _consumerRefCounts[normalizedKey] = 1;
    _consumerCreatedQueries.add(query);
    return query;
  }

  /// Release a consumer-managed [ZenQuery] reference, disposing it when the
  /// last consumer unmounts (if it was created by a consumer).
  void releaseConsumerQuery(String normalizedKey, ZenQuery queryToRelease) {
    final count = (_consumerRefCounts[normalizedKey] ?? 1) - 1;
    if (count <= 0) {
      _consumerRefCounts.remove(normalizedKey);
      if (_consumerCreatedQueries.remove(queryToRelease) &&
          !queryToRelease.isDisposed) {
        queryToRelease.dispose();
      }
    } else {
      _consumerRefCounts[normalizedKey] = count;
    }
  }

  /// Clear consumer refcount and ownership tracking tables on this container.
  void resetConsumerTracking() {
    _consumerRefCounts.clear();
    _consumerCreatedQueries.clear();
  }

  /// Whether this container holds a registration or override for [T] in any
  /// live scope, without lazily creating [rootScope] or instantiating factories.
  bool containsRegistration<T>({String? tag}) {
    if (hasOverride<T>(tag: tag)) return true;
    for (final scope in _activeScopes) {
      if (!scope.isDisposed && scope.existsInThisScope<T>(tag: tag)) {
        return true;
      }
    }
    return false;
  }

  /// Builds a context-aware suggestion when `ZenScope.find<T>()` fails.
  ///
  /// Invoked exclusively on the throw path (zero overhead on lookup hits and
  /// zero lazy-factory instantiation). In debug mode, detects split-brain
  /// lookups between [ZenContainer.global] (`Zen.find` / `.to`) and active
  /// `ZenRootScope` containers in both directions.
  String? buildNotFoundSuggestion<T>({
    required ZenScope scope,
    String? tag,
  }) {
    final typeName = T.toString();
    final tagArg = tag != null ? "tag: '$tag'" : '';
    final tagSuffix = tag != null ? ", tag: '$tag'" : '';
    final isGlobal = identical(this, ZenContainer._global);

    if (kDebugMode) {
      if (isGlobal) {
        final matches = <String>[];
        for (final other in ZenContainer.activeContainers) {
          if (!identical(other, ZenContainer._global) &&
              other.containsRegistration<T>(tag: tag)) {
            matches.add("'${other.name}'");
          }
        }
        if (matches.isNotEmpty) {
          return '$typeName was not found in ZenContainer.global, but IS '
              'registered in active ZenRootScope container(s): '
              '${matches.join(', ')}. Use '
              'context.findInScope<$typeName>($tagArg) in widgets, '
              'scope.find<$typeName>($tagArg) in modules or '
              'ZenProvider.scoped, or constructor injection / late final '
              'container.find<$typeName>($tagArg) in controllers instead of '
              'Zen.find / .to.';
        }
      } else if (ZenContainer._global.containsRegistration<T>(tag: tag)) {
        return "$typeName was not found in container '$name', but IS "
            'registered in ZenContainer.global. Register it in your '
            'ZenRootScope (via modules: or onInit: (c) => '
            'c.put($typeName()$tagSuffix)) instead of Zen.put().';
      }
    }

    final isRootScope = identical(scope, _rootScope);
    final optionalHint = 'or if $typeName is optional, use '
        'findOrNull<$typeName>($tagArg) or '
        'context.findInScopeOrNull<$typeName>($tagArg).';

    if (!isRootScope) {
      final scopeLabel = scope.name != null ? "'${scope.name}'" : 'this scope';
      final parentTarget =
          isGlobal ? 'a parent scope' : 'a parent scope / ZenRootScope';
      return 'Register $typeName in $scopeLabel (or $parentTarget) via '
          'scope.put($typeName()$tagSuffix); — $optionalHint';
    }

    if (!isGlobal) {
      return 'scope.put($typeName()$tagSuffix); '
          '(or register in ZenRootScope modules: / onInit:) — $optionalHint';
    }

    return null;
  }
}
