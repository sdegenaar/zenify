import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:zenify/query/core/query_key.dart';
import 'package:zenify/query/core/zen_storage.dart';

import '../../core/zen_container.dart';
import '../../core/zen_logger.dart';
import '../logic/zen_query.dart';
import '../logic/zen_stream_query.dart';
import 'zen_query_config.dart';
import 'zen_query_enums.dart';
import 'zen_query_filter.dart';

/// Cache entry for a query
class _CacheEntry<T> {
  final T data;
  final DateTime timestamp;
  final Duration? cacheTime;
  Timer? expiryTimer;

  _CacheEntry({
    required this.data,
    required this.timestamp,
    this.cacheTime,
  });

  bool get isExpired {
    if (cacheTime == null) return false;
    return DateTime.now().difference(timestamp) > cacheTime!;
  }
}

/// Global cache manager for ZenQuery instances
///
/// Supports both global queries and scope-aware queries for flexible
/// lifecycle management and cache isolation.
///
/// Handles:
/// - Query deduplication
/// - Cache invalidation
/// - Memory management
/// - Query coordination
/// - Smart refetching (Focus/Reconnect)
class ZenQueryCache {
  final ZenContainer? _container;

  ZenContainer get _owner => _container ?? ZenContainer.global;

  /// Creates a [ZenQueryCache] scoped to [container] (defaults to [ZenContainer.global]).
  ZenQueryCache({ZenContainer? container}) : _container = container {
    ensureLifecycleObserver();
  }

  /// Ensures this cache is subscribed to its container's `ZenLifecycleManager`
  /// app lifecycle events.
  void ensureLifecycleObserver() {
    _owner.lifecycleManager.addLifecycleListener(_onLifecycleChanged);
  }

  /// Global query cache facade backed by [ZenContainer.global].
  static ZenQueryCache get instance => ZenContainer.global.queryCache;

  // Map of query key to query instance
  final Map<String, ZenQuery> _queries = {};

  // Map of cache key to active stream query instance
  final Map<String, ZenStreamQuery> _streamQueries = {};

  // Track which queries belong to which scope
  final Map<String, Set<String>> _scopeQueries = {};

  // Track which stream queries belong to which scope
  final Map<String, Set<String>> _scopeStreamQueries = {};

  // Tag index: tag -> Set of query keys that carry that tag
  final Map<String, Set<String>> _tagIndex = {};

  /// Cached data by key
  final Map<String, _CacheEntry> _cache = {};

  /// Pending fetches by key (for deduplication)
  final Map<String, Future> _pendingFetches = {};

  /// Whether to use real timers (false in tests to avoid pending timer issues)
  bool _useRealTimers = true;

  /// Network status subscription
  StreamSubscription<bool>? _networkSubscription;
  bool _isOnline = true;

  /// Queries that want to retry their full fetch cycle when connectivity returns.
  /// Populated by ZenQuery when `retryWhenOnline=true` and retries are exhausted offline.
  final Set<ZenQuery> _retryWhenOnlineQueue = {};

  /// Whether the app is currently connected to the network
  bool get isOnline => _isOnline;

  /// Global storage implementation
  ZenStorage? _storage;

  /// Set the global storage implementation for persistence
  void setStorage(ZenStorage storage) {
    _storage = storage;
  }

  /// Configure timer behavior for testing
  ///
  /// Set [useRealTimers] to false in tests to prevent pending timer errors.
  /// This is automatically called by ZenTestMode.
  void configureForTesting({bool useRealTimers = false}) {
    _useRealTimers = useRealTimers;
  }

  /// Whether real timers are being used (false in test mode)
  bool get useRealTimers => _useRealTimers;

  /// Set the network connectivity stream
  void setNetworkStream(Stream<bool> stream) {
    _networkSubscription?.cancel();
    _networkSubscription = stream.listen((isOnline) {
      final wasOffline = !_isOnline;
      _isOnline = isOnline;

      if (wasOffline && isOnline) {
        ZenLogger.logDebug(
            'Network reconnected. Refetching eligible queries...');
        _drainRetryWhenOnlineQueue();
        _refetchOnReconnect();
      }
    });
  }

  void _onLifecycleChanged(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ZenLogger.logDebug('App resumed. Refetching eligible queries...');
      _refetchOnFocus();
    }
  }

  /// Manually trigger a lifecycle change for testing purposes.
  /// Use this instead of [didChangeAppLifecycleState] in tests.
  @visibleForTesting
  void simulateLifecycleState(AppLifecycleState state) {
    _onLifecycleChanged(state);
  }

  void _refetchOnFocus() {
    for (final query in _queries.values.toList()) {
      if (query.isDisposed) continue;

      if (query.config.refetchOnFocus
              .shouldRefetch(query.isStale || query.hasError) &&
          !query.isLoading.value) {
        if (query.enabled.value) {
          query.refetch().then((_) {}, onError: (_) {});
        }
      }
    }
  }

  void _refetchOnReconnect() {
    for (final query in _queries.values.toList()) {
      if (query.isDisposed) continue;

      if (query.config.refetchOnReconnect
              .shouldRefetch(query.isStale || query.hasError) &&
          !query.isLoading.value) {
        if (query.enabled.value) {
          query.refetch().then((_) {}, onError: (_) {});
        }
      }
    }
  }

  /// Register a query to retry its full fetch cycle when connectivity returns.
  ///
  /// Called internally by [ZenQuery] when `retryWhenOnline` is true and retries
  /// are exhausted while the device is offline.
  void registerRetryWhenOnline(ZenQuery query) {
    if (!query.isDisposed) {
      _retryWhenOnlineQueue.add(query);
      ZenLogger.logDebug(
          'Query "${query.queryKey}" queued for retry-when-online.');
    }
  }

  /// Unregister a query from the retry-when-online queue (e.g., on dispose).
  void unregisterRetryWhenOnline(ZenQuery query) {
    _retryWhenOnlineQueue.remove(query);
  }

  /// Drain all queries waiting for connectivity and restart their retry cycles.
  void _drainRetryWhenOnlineQueue() {
    if (_retryWhenOnlineQueue.isEmpty) return;

    final toRetry = _retryWhenOnlineQueue.toList();
    _retryWhenOnlineQueue.clear();

    ZenLogger.logDebug(
        'Draining retry-when-online queue: ${toRetry.length} queries.');

    for (final query in toRetry) {
      if (query.isDisposed || !query.enabled.value) continue;
      // Force a fresh fetch — this resets _retryAttempt and runs the full
      // retry cycle again with exponential backoff.
      query.fetch(force: true).then((_) {}, onError: (_) {});
    }
  }

  /// Register a query in the cache
  void register<T>(ZenQuery<T> query) {
    _queries[query.queryKey] = query;
    _indexTags(query.queryKey, query.tags);
    ZenLogger.logDebug('Registered global query: ${query.queryKey}');
  }

  /// Register a scoped query with automatic scope tracking
  void registerScoped<T>(ZenQuery<T> query, String scopedKey, String scopeId) {
    _queries[scopedKey] = query;
    _indexTags(scopedKey, query.tags);

    // Track which queries belong to this scope
    _scopeQueries.putIfAbsent(scopeId, () => <String>{}).add(scopedKey);

    ZenLogger.logDebug(
      'Registered scoped query: ${query.queryKey} '
      '(scopedKey: $scopedKey, scopeId: $scopeId)',
    );
  }

  /// Unregister a query from the cache
  void unregister(String queryKey) {
    final query = _queries.remove(queryKey);
    _unindexTags(queryKey);

    // Remove from scope tracking if it was a scoped query
    _scopeQueries.forEach((scopeId, keys) {
      keys.remove(queryKey);
    });

    // Clean up empty scope entries
    _scopeQueries.removeWhere((key, value) => value.isEmpty);

    if (query != null) {
      ZenLogger.logDebug('Unregistered query: $queryKey');
    }
  }

  /// Register a global [ZenStreamQuery] in the cache for lookup, tag indexing,
  /// invalidation, and DevTools visibility.
  void registerStream<T>(ZenStreamQuery<T> streamQuery) {
    _streamQueries[streamQuery.cacheKey] = streamQuery;
    _indexTags(streamQuery.cacheKey, streamQuery.tags);
    ZenLogger.logDebug('Registered stream query: ${streamQuery.queryKey}');
  }

  /// Register a scoped [ZenStreamQuery] with automatic scope tracking.
  void registerScopedStream<T>(
    ZenStreamQuery<T> streamQuery,
    String scopedKey,
    String scopeId,
  ) {
    _streamQueries[scopedKey] = streamQuery;
    _indexTags(scopedKey, streamQuery.tags);
    _scopeStreamQueries.putIfAbsent(scopeId, () => <String>{}).add(scopedKey);
    ZenLogger.logDebug(
      'Registered scoped stream query: ${streamQuery.queryKey} '
      '(scopedKey: $scopedKey, scopeId: $scopeId)',
    );
  }

  /// Unregister a [ZenStreamQuery] from the cache.
  void unregisterStream(String cacheKey) {
    final removed = _streamQueries.remove(cacheKey);
    if (!_queries.containsKey(cacheKey)) {
      _unindexTags(cacheKey);
    }
    _scopeStreamQueries.forEach((_, keys) => keys.remove(cacheKey));
    _scopeStreamQueries.removeWhere((_, keys) => keys.isEmpty);
    if (removed != null) {
      ZenLogger.logDebug('Unregistered stream query: $cacheKey');
    }
  }

  /// Retrieve an active [ZenStreamQuery] by key.
  ZenStreamQuery<T>? getStreamQuery<T>(Object queryKey) {
    final normalizedKey = QueryKey.normalize(queryKey);
    return _streamQueries[normalizedKey] as ZenStreamQuery<T>?;
  }

  /// Returns all registered [ZenStreamQuery] instances.
  List<ZenStreamQuery> getAllStreamQueries() => _streamQueries.values.toList();

  // ---------------------------------------------------------------------------
  // Tag index helpers
  // ---------------------------------------------------------------------------

  void _indexTags(String queryKey, List<String> tags) {
    for (final tag in tags) {
      _tagIndex.putIfAbsent(tag, () => <String>{}).add(queryKey);
    }
  }

  void _unindexTags(String queryKey) {
    for (final keys in _tagIndex.values) {
      keys.remove(queryKey);
    }
    _tagIndex.removeWhere((_, keys) => keys.isEmpty);
  }

  /// Invalidate all queries in a specific scope
  void invalidateScope(String scopeId) {
    final scopeQueries = _scopeQueries[scopeId];
    if (scopeQueries == null) return;

    int invalidatedCount = 0;
    for (final key in scopeQueries) {
      final query = _queries[key];
      if (query != null && !query.isDisposed) {
        query.invalidate();
        invalidatedCount++;
      }
    }

    ZenLogger.logDebug(
      'Invalidated $invalidatedCount queries in scope: $scopeId',
    );
  }

  /// Refetch all queries in a specific scope
  Future<void> refetchScope(String scopeId) async {
    final scopeQueries = _scopeQueries[scopeId];
    if (scopeQueries == null) return;

    final refetchFutures = <Future>[];
    for (final key in scopeQueries) {
      final query = _queries[key];
      if (query != null && !query.isDisposed) {
        refetchFutures.add(query.refetch().catchError((e) {
          // coverage:ignore-start
          ZenLogger.logWarning(
            'Failed to refetch query $key in scope $scopeId: $e',
          );
          // coverage:ignore-end
        }));
      }
    }

    await Future.wait(refetchFutures);
    ZenLogger.logDebug(
        'Refetched ${refetchFutures.length} queries in scope: $scopeId');
  }

  /// Clear all queries and stream queries in a specific scope
  void clearScope(String scopeId) {
    final scopeQueries = _scopeQueries[scopeId];
    final scopeStreams = _scopeStreamQueries[scopeId];
    if (scopeQueries == null && scopeStreams == null) return;

    int clearedCount = 0;
    if (scopeQueries != null) {
      final keysToRemove = List<String>.from(scopeQueries);
      for (final key in keysToRemove) {
        _cache[key]?.expiryTimer?.cancel();
        _cache.remove(key);
        _queries.remove(key);
        _pendingFetches.remove(key);
        _unindexTags(key);
      }
      clearedCount += keysToRemove.length;
      _scopeQueries.remove(scopeId);
    }

    if (scopeStreams != null) {
      final streamKeys = List<String>.from(scopeStreams);
      for (final key in streamKeys) {
        _cache[key]?.expiryTimer?.cancel();
        _cache.remove(key);
        final streamQuery = _streamQueries.remove(key);
        _unindexTags(key);
        if (streamQuery != null && !streamQuery.isDisposed) {
          streamQuery.dispose();
        }
      }
      clearedCount += streamKeys.length;
      _scopeStreamQueries.remove(scopeId);
    }

    ZenLogger.logDebug('Cleared $clearedCount queries from scope: $scopeId');
  }

  /// Get all queries in a specific scope
  List<ZenQuery> getScopeQueries(String scopeId) {
    final scopeQueries = _scopeQueries[scopeId];
    if (scopeQueries == null) return [];

    return scopeQueries
        .map((key) => _queries[key])
        .whereType<ZenQuery>()
        .toList();
  }

  /// Get statistics about scope queries
  Map<String, dynamic> getScopeStats(String scopeId) {
    final queries = getScopeQueries(scopeId);

    return {
      'total': queries.length,
      'loading': queries.where((q) => q.isLoading.value).length,
      'success':
          queries.where((q) => q.status.value == ZenQueryStatus.success).length,
      'error':
          queries.where((q) => q.status.value == ZenQueryStatus.error).length,
      'stale': queries.where((q) => q.isStale).length,
    };
  }

  /// Get query by key
  ZenQuery<T>? getQuery<T>(Object queryKey) {
    // Changed to Object
    final normalizedKey = QueryKey.normalize(queryKey);
    return _queries[normalizedKey] as ZenQuery<T>?;
  }

  /// Get all queries
  List<ZenQuery> get queries => _queries.values.toList();

  /// Get all queries (for lifecycle management)
  List<ZenQuery> getAllQueries() => _queries.values.toList();

  /// Returns all active queries matching [filter].
  ///
  /// If [filter] is omitted or null, returns all active (non-disposed) queries in the cache.
  List<ZenQuery> getQueries([ZenQueryFilter? filter]) {
    final all = _queries.values.where((q) => !q.isDisposed);
    if (filter == null) {
      return all.toList();
    }
    return all.where((q) => filter.matches(q)).toList();
  }

  // coverage:ignore-start
  /// Returns all tags associated with a given [key] (from active queries or tag index).
  List<String> _getTagsForKey(String key) {
    final query = _queries[key];
    if (query != null && !query.isDisposed) {
      return query.tags;
    }
    final result = <String>[];
    _tagIndex.forEach((tag, keys) {
      if (keys.contains(key)) {
        result.add(tag);
      }
    });
    return result;
  }
  // coverage:ignore-end

  /// Returns all query keys matching [filter] across active queries and cached entries.
  List<String> getMatchingKeys(ZenQueryFilter filter) {
    final allKeys = <String>{..._queries.keys, ..._cache.keys};
    final matchingKeys = <String>[];

    for (final key in allKeys) {
      final query = _queries[key];
      if (query != null) {
        if (filter.matches(query)) {
          matchingKeys.add(key);
        }
      } else {
        // Cache-only entry (not mounted as active ZenQuery)
        final tags = _getTagsForKey(key);
        final entry = _cache[key];
        final isStale = entry == null || entry.isExpired;
        if (filter.matchesKeyAndTags(
          key,
          queryTags: tags,
          queryIsStale: isStale,
          queryIsFetching: false,
        )) {
          matchingKeys.add(key);
        }
      }
    }
    return matchingKeys;
  }

  /// Mirror a [ZenStreamQuery]'s latest event into the memory cache without
  /// spawning a background expiry timer (so widget tests using streams never
  /// fail with pending timers; expiration is still checked lazily via `isExpired`).
  void updateStreamCache<T>(String cacheKey, T data, DateTime timestamp) {
    final streamQuery = _streamQueries[cacheKey];
    final cacheTime =
        streamQuery?.config.cacheTime ?? const Duration(minutes: 5);
    _cache[cacheKey]?.expiryTimer?.cancel();
    _cache[cacheKey] = _CacheEntry<T>(
      data: data,
      timestamp: timestamp,
      cacheTime: cacheTime,
    );
  }

  /// Update cache for a query
  void updateCache<T>(String queryKey, T data, DateTime timestamp) {
    _storeCacheData<T>(queryKey, data, timestamp);
  }

  void _storeCacheData<T>(
    String queryKey,
    T data,
    DateTime timestamp, {
    Duration? cacheTime,
  }) {
    final query = _queries[queryKey];
    // Allow caching even without a query instance (e.g. fetchQuery / prefetch)
    // Default to 5 minutes if no query/config available
    final effectiveCacheTime =
        cacheTime ?? query?.config.cacheTime ?? const Duration(minutes: 5);

    _setCacheEntry(queryKey, data, timestamp, effectiveCacheTime);

    // Persist and sync if an active query instance is registered
    if (query != null && !query.isDisposed) {
      // 1. Notify active query instance to update UI (Optimistic Updates / Fetch / Prefetch)
      // Use dynamic dispatch to handle generic type erasure safely
      try {
        (query as dynamic).setData(data);
        // coverage:ignore-start
      } catch (e) {
        ZenLogger.logWarning(
          'Failed to propagate cache update to query $queryKey: $e',
        );
        // coverage:ignore-end
      }

      // 2. Persist
      if (query.config.persist) {
        _persistQuery(
            queryKey, data, timestamp, query.config as ZenQueryConfig<T>);
      }
    }
  }

  Future<void> _persistQuery<T>(
    String key,
    T data,
    DateTime timestamp,
    ZenQueryConfig<T> config,
  ) async {
    final storage = config.storage ?? _storage;
    if (storage == null) {
      ZenLogger.logWarning(
          'Query $key is marked for persistence but no storage is configured.');
      return;
    }

    if (config.toJson == null) {
      ZenLogger.logWarning(
          'Query $key is marked for persistence but toJson is not provided.');
      return;
    }

    try {
      final jsonData = config.toJson!(data);
      final entry = {
        'data': jsonData,
        'timestamp': timestamp.millisecondsSinceEpoch,
        'version': 1,
      };
      await storage.write(key, entry);
      ZenLogger.logDebug('Persisted query: $key');
    } catch (e, stack) {
      // coverage:ignore-start
      ZenLogger.logError('Failed to persist query $key', e, stack);
      // coverage:ignore-end
    }
  }

  /// Try to hydrate a query from storage
  Future<T?> hydrate<T>(
    String key,
    ZenQueryConfig<T> config,
  ) async {
    final storage = config.storage ?? _storage;
    if (storage == null) return null;
    if (config.fromJson == null) return null;

    try {
      final entry = await storage.read(key);
      if (entry == null) return null;

      final timestamp =
          DateTime.fromMillisecondsSinceEpoch(entry['timestamp'] as int);

      // Check if expired based on cacheTime
      final cacheTime = config.cacheTime;
      if (DateTime.now().difference(timestamp) > cacheTime) {
        await storage.delete(key);
        return null;
      }

      final data = config.fromJson!(entry['data'] as Map<String, dynamic>);

      // Populate memory cache with original persisted timestamp without re-writing storage
      _setCacheEntry(key, data, timestamp, cacheTime);

      ZenLogger.logDebug('Hydrated query: $key');
      return data;
    } catch (e, stack) {
      ZenLogger.logError('Failed to hydrate query $key', e, stack);
      return null;
    }
  }

  void _setCacheEntry<T>(
      String key, T data, DateTime timestamp, Duration? cacheTime) {
    // Cancel existing expiry timer
    _cache[key]?.expiryTimer?.cancel();

    // Create new cache entry
    final entry = _CacheEntry<T>(
      data: data,
      timestamp: timestamp,
      cacheTime: cacheTime,
    );

    // Setup expiry timer if cacheTime is set AND we're using real timers
    if (entry.cacheTime != null && _useRealTimers) {
      entry.expiryTimer = Timer(entry.cacheTime!, () {
        _cache.remove(key);
      });
    }

    _cache[key] = entry;
  }

  /// Fetches data for [queryKey], returning cached data immediately if still
  /// fresh (unless [force] is `true`).
  ///
  /// Unlike [prefetch], this returns non-nullable [T] and **rethrows** any
  /// error thrown by [fetcher]. Concurrent calls for the same key are
  /// deduplicated, and the fetched result updates both the memory cache and
  /// any active [ZenQuery] registered under [queryKey].
  Future<T> fetchQuery<T>({
    required Object queryKey,
    required Future<T> Function() fetcher,
    Duration? staleTime,
    Duration? cacheTime,
    bool force = false,
  }) async {
    final normalizedKey = QueryKey.normalize(queryKey);

    if (!force && _isDataFresh(normalizedKey, staleTime)) {
      return getCachedData<T>(normalizedKey) as T;
    }

    _owner.activeFetches.value++;
    try {
      final data = await deduplicateFetch(normalizedKey, fetcher);

      if (_owner.isDisposed) {
        return data;
      }

      _storeCacheData<T>(
        normalizedKey,
        data,
        DateTime.now(),
        cacheTime: cacheTime,
      );
      return data;
    } finally {
      _owner.decrementActiveFetches();
    }
  }

  /// Ensures non-expired cached data exists for [queryKey] and returns it.
  ///
  /// Ideal for `GoRouter.redirect` guards, deep links, and `ZenModule.onInit`
  /// preloading:
  /// - If non-expired cached data exists, returns it immediately without
  ///   blocking on a network request.
  /// - When [revalidateIfStale] is `true` and cached data is stale according to
  ///   [staleTime], triggers a non-blocking background refresh via [prefetch].
  /// - If no non-expired cached data exists, delegates to [fetchQuery]
  ///   (deduplicated and rethrowing on error).
  Future<T> ensureQueryData<T>({
    required Object queryKey,
    required Future<T> Function() fetcher,
    Duration? staleTime,
    Duration? cacheTime,
    bool revalidateIfStale = false,
  }) async {
    final normalizedKey = QueryKey.normalize(queryKey);

    if (hasCachedData(normalizedKey)) {
      final cached = getCachedData<T>(normalizedKey) as T;
      if (revalidateIfStale && !_isDataFresh(normalizedKey, staleTime)) {
        unawaited(
          prefetch<T>(
            queryKey: queryKey,
            fetcher: fetcher,
            staleTime: staleTime,
            cacheTime: cacheTime,
          ),
        );
      }
      return cached;
    }

    return fetchQuery<T>(
      queryKey: queryKey,
      fetcher: fetcher,
      staleTime: staleTime,
      cacheTime: cacheTime,
    );
  }

  /// Prefetch data and store it in the cache if it's not already fresh.
  ///
  /// Swallows errors and returns `null` on failure. Use [fetchQuery] or
  /// [ensureQueryData] when you want errors rethrown.
  Future<T?> prefetch<T>({
    required Object queryKey,
    required Future<T> Function() fetcher,
    Duration? staleTime,
    Duration? cacheTime,
  }) async {
    try {
      return await fetchQuery<T>(
        queryKey: queryKey,
        fetcher: fetcher,
        staleTime: staleTime,
        cacheTime: cacheTime,
      );
    } catch (e) {
      final normalizedKey = QueryKey.normalize(queryKey);
      ZenLogger.logWarning('Prefetch failed for $normalizedKey: $e');
      return null;
    }
  }

  /// Returns whether queries are currently fetching.
  ///
  /// Can optionally be filtered by:
  /// - [filter]: Matches queries using a [ZenQueryFilter].
  /// - [queryKey]: Checks if the specific query matching the key is currently fetching.
  /// - [tag]: Checks if any query with the given tag is currently fetching.
  /// - [predicate]: Checks if any query matching the custom predicate is currently fetching.
  ///
  /// If no filters are provided, returns whether ANY query in the application is currently fetching (`ZenQuery.anyFetching`).
  bool isFetching({
    ZenQueryFilter? filter,
    Object? queryKey,
    String? tag,
    bool Function(ZenQuery query)? predicate,
  }) {
    if (filter != null) {
      return _queries.values.any((q) => filter.matches(q) && q.isFetching);
    }

    if (queryKey != null) {
      final normalizedKey = QueryKey.normalize(queryKey);
      final query = _queries[normalizedKey];
      return query != null && !query.isDisposed && query.isFetching;
    }

    if (tag != null) {
      final queries = getQueriesByTag(tag);
      return queries.any((q) => q.isFetching);
    }

    if (predicate != null) {
      return _queries.values
          .where((q) => !q.isDisposed)
          .any((q) => predicate(q) && q.isFetching);
    }

    return _owner.isFetching;
  }

  /// Returns the count of queries currently fetching (optionally filtered by [filter], [queryKey], [tag], or [predicate]).
  int isFetchingCount({
    ZenQueryFilter? filter,
    Object? queryKey,
    String? tag,
    bool Function(ZenQuery query)? predicate,
  }) {
    if (filter != null) {
      return _queries.values
          .where((q) => filter.matches(q) && q.isFetching)
          .length;
    }

    if (queryKey != null) {
      final normalizedKey = QueryKey.normalize(queryKey);
      final query = _queries[normalizedKey];
      return (query != null && !query.isDisposed && query.isFetching) ? 1 : 0;
    }

    if (tag != null) {
      final queries = getQueriesByTag(tag);
      return queries.where((q) => q.isFetching).length;
    }

    if (predicate != null) {
      return _queries.values
          .where((q) => !q.isDisposed)
          .where((q) => predicate(q) && q.isFetching)
          .length;
    }

    return _owner.activeFetches.value;
  }

  bool _isDataFresh(String key, Duration? overrideStaleTime) {
    final entry = _cache[key];
    if (entry == null || entry.isExpired) return false;

    final query = _queries[key];
    final staleDuration = overrideStaleTime ??
        query?.config.staleTime ??
        Duration.zero; // coverage:ignore-line

    return DateTime.now().difference(entry.timestamp) <= staleDuration;
  }

  /// Check if non-expired cached data exists for [queryKey].
  bool hasCachedData(Object queryKey) {
    final normalizedKey = QueryKey.normalize(queryKey);
    final entry = _cache[normalizedKey];
    return entry != null && !entry.isExpired;
  }

  /// Clear cached data for [queryKey] while preserving any registered [ZenQuery]
  /// instance so rollbacks, invalidations, and subsequent refetches still work.
  void clearCacheEntry(Object queryKey) {
    final normalizedKey = QueryKey.normalize(queryKey);
    _cache[normalizedKey]?.expiryTimer?.cancel();
    _cache.remove(normalizedKey);

    final query = _queries[normalizedKey];
    if (query != null && !query.isDisposed) {
      query.data.value = null;
      query.status.value = ZenQueryStatus.idle;
      query.update();
    }
  }

  /// Get cached data for a query
  T? getCachedData<T>(Object queryKey) {
    // Changed to Object
    final normalizedKey = QueryKey.normalize(queryKey);
    final entry = _cache[normalizedKey];
    if (entry == null || entry.isExpired) {
      return null;
    }
    return entry.data as T?;
  }

  /// Functionally update cached data for a single query.
  ///
  /// [updater] receives the previous data and returns new data.
  /// Automatically sets the timestamp to now.
  void setQueryData<T>(Object queryKey, T Function(T? oldData) updater) {
    final normalizedKey = QueryKey.normalize(queryKey);
    final oldData = getCachedData<T>(normalizedKey);
    final newData = updater(oldData);

    updateCache(normalizedKey, newData, DateTime.now());
  }

  /// Functionally update cached data for all queries matching [filter].
  ///
  /// [updater] receives the previous data and returns new data for each matching query.
  /// Queries whose data type does not match [T] are safely skipped.
  void setQueriesData<T>(
    ZenQueryFilter filter,
    T Function(T? oldData) updater,
  ) {
    final matchingKeys = getMatchingKeys(filter);
    int updatedCount = 0;
    for (final key in matchingKeys) {
      final query = _queries[key];
      if (query != null && query is! ZenQuery<T>) {
        ZenLogger.logDebug(
          'Skipping setQueriesData<$T> for "$key": query type is ${query.runtimeType}',
        );
        continue;
      }
      final entry = _cache[key];
      if (entry != null && !entry.isExpired && entry.data is! T?) {
        ZenLogger.logDebug(
          'Skipping setQueriesData<$T> for "$key": cached type is ${entry.data.runtimeType}',
        );
        continue;
      }
      final oldData = getCachedData<T>(key);
      final newData = updater(oldData);
      updateCache(key, newData, DateTime.now());
      updatedCount++;
    }
    ZenLogger.logDebug(
      'Batch updated data for $updatedCount queries matching filter',
    );
  }

  /// Cancel any in-flight fetch requests for all active queries matching [filter].
  void cancelQueries(ZenQueryFilter filter) {
    final matching = getQueries(filter);
    int count = 0;
    for (final query in matching) {
      if (query.isFetching) {
        query.cancel('Cancelled by ZenQueryFilter');
        count++;
      }
    }
    ZenLogger.logDebug('Cancelled $count in-flight queries matching filter');
  }

  /// Reset all active queries matching [filter] back to their initial/idle state.
  void resetQueries(ZenQueryFilter filter) {
    final matching = getQueries(filter);
    for (final query in matching) {
      query.reset();
    }
    ZenLogger.logDebug('Reset ${matching.length} queries matching filter');
  }

  /// Remove all queries and cache entries matching [filter] completely from the cache.
  void removeQueries(ZenQueryFilter filter) {
    final matchingKeys = getMatchingKeys(filter);
    for (final key in matchingKeys) {
      removeQuery(key);
    }
    ZenLogger.logDebug(
        'Removed ${matchingKeys.length} queries matching filter');
  }

  /// Get cached timestamp for a query
  DateTime? getTimestamp(Object queryKey) {
    final normalizedKey = QueryKey.normalize(queryKey);
    return _cache[normalizedKey]?.timestamp;
  }

  /// Invalidate query (mark as stale; resubscribes matching [ZenStreamQuery])
  void invalidateQuery(Object queryKey) {
    final normalizedKey = QueryKey.normalize(queryKey);
    final query = _queries[normalizedKey];
    if (query != null) {
      query.invalidate();
    }
    final streamQuery = _streamQueries[normalizedKey];
    if (streamQuery != null && !streamQuery.isDisposed) {
      streamQuery.resubscribe();
    }
  }

  /// Invalidate queries matching [filterOrPredicate] (mark as stale and refetch if active;
  /// resubscribes matching [ZenStreamQuery] instances).
  ///
  /// Can be called with:
  /// - [ZenQueryFilter]: Invalidates all queries matching the filter criteria.
  /// - [bool Function(String key)]: Invalidates queries whose key matches the predicate.
  /// - [bool Function(ZenQuery query)]: Invalidates queries matching the query predicate.
  /// - `null` or no arguments: Invalidates ALL active queries in the cache.
  void invalidateQueries([dynamic filterOrPredicate]) {
    if (filterOrPredicate == null) {
      int count = 0;
      for (final query in _queries.values.toList()) {
        if (!query.isDisposed) {
          query.invalidate();
          count++;
        }
      }
      for (final streamQuery in _streamQueries.values.toList()) {
        if (!streamQuery.isDisposed) {
          streamQuery.resubscribe();
          count++;
        }
      }
      ZenLogger.logDebug('Invalidated all $count active queries');
    } else if (filterOrPredicate is ZenQueryFilter) {
      final matching = getQueries(filterOrPredicate);
      for (final query in matching) {
        query.invalidate();
      }
      for (final entry in _streamQueries.entries.toList()) {
        final sq = entry.value;
        if (!sq.isDisposed &&
            filterOrPredicate.matchesKeyAndTags(
              sq.queryKey,
              queryTags: sq.tags,
              queryIsStale: false,
              queryIsFetching: sq.isLoading.value,
            )) {
          sq.resubscribe();
        }
      }
      ZenLogger.logDebug(
          'Invalidated ${matching.length} queries matching filter');
    } else if (filterOrPredicate is bool Function(String key)) {
      final allKeys = <String>{..._queries.keys, ..._streamQueries.keys};
      for (final key in allKeys) {
        if (filterOrPredicate(key)) {
          invalidateQuery(key);
        }
      }
    } else if (filterOrPredicate is bool Function(ZenQuery query)) {
      for (final query in _queries.values.toList()) {
        if (!query.isDisposed && filterOrPredicate(query)) {
          query.invalidate();
        }
      }
    }
  }

  /// Invalidate all queries with a prefix
  void invalidateQueriesWithPrefix(String prefix) {
    invalidateQueries((String key) => key.startsWith(prefix));
  }

  /// Invalidate all queries that carry [tag].
  ///
  /// Tags are assigned at query creation:
  /// ```dart
  /// ZenQuery<User>(
  ///   queryKey: 'user:123',
  ///   tags: ['user', 'profile'],
  ///   fetcher: (_) => api.getUser(123),
  /// );
  ///
  /// // Invalidate everything tagged 'user':
  /// Zen.queryCache.invalidateQueriesByTag('user');
  /// ```
  void invalidateQueriesByTag(String tag) {
    final keys = _tagIndex[tag];
    if (keys == null || keys.isEmpty) return;

    int count = 0;
    for (final key in keys.toList()) {
      final query = _queries[key];
      if (query != null && !query.isDisposed) {
        query.invalidate();
        count++;
      }
      final streamQuery = _streamQueries[key];
      if (streamQuery != null && !streamQuery.isDisposed) {
        streamQuery.resubscribe();
        count++;
      }
    }
    ZenLogger.logDebug('Invalidated $count queries with tag: $tag');
  }

  /// Invalidate all queries whose keys match a glob-style [pattern].
  ///
  /// Supports `*` as a wildcard anywhere in the pattern:
  /// ```dart
  /// // All user entity queries:
  /// Zen.queryCache.invalidateQueriesByPattern('user:*');
  ///
  /// // All comment sub-queries regardless of entity:
  /// Zen.queryCache.invalidateQueriesByPattern('*:comments');
  ///
  /// // Any key containing 'feed':
  /// Zen.queryCache.invalidateQueriesByPattern('*feed*');
  /// ```
  void invalidateQueriesByPattern(String pattern) {
    final matches = _matchPattern(pattern);
    int count = 0;
    for (final key in matches) {
      final query = _queries[key];
      if (query != null && !query.isDisposed) {
        query.invalidate();
        count++;
      }
    }
    ZenLogger.logDebug('Invalidated $count queries matching pattern: $pattern');
  }

  /// Returns all query keys currently registered under [tag].
  List<String> getKeysByTag(String tag) {
    return (_tagIndex[tag] ?? {}).toList();
  }

  /// Returns all live (non-disposed) queries that carry [tag].
  List<ZenQuery> getQueriesByTag(String tag) {
    final keys = _tagIndex[tag];
    if (keys == null) return []; // coverage:ignore-line
    return keys
        .map((k) => _queries[k])
        .whereType<ZenQuery>()
        .where((q) => !q.isDisposed)
        .toList();
  }

  /// Refetch a query by key
  Future<void> refetchQuery(Object queryKey) async {
    final normalizedKey = QueryKey.normalize(queryKey);
    final query = _queries[normalizedKey];
    if (query != null && !query.isDisposed) {
      await query.refetch();
    }
  }

  /// Refetch all queries matching [filterOrPredicate].
  ///
  /// Can be called with:
  /// - [ZenQueryFilter]: Refetches all queries matching the filter criteria.
  /// - [bool Function(String key)]: Refetches queries whose key matches the predicate.
  /// - [bool Function(ZenQuery query)]: Refetches queries matching the query predicate.
  /// - `null` or no arguments: Refetches ALL active enabled queries in the cache.
  Future<void> refetchQueries([dynamic filterOrPredicate]) async {
    final List<ZenQuery> queriesToRefetch;
    if (filterOrPredicate == null) {
      queriesToRefetch = _queries.values
          .where((q) => !q.isDisposed && q.enabled.value)
          .toList();
    } else if (filterOrPredicate is ZenQueryFilter) {
      queriesToRefetch =
          getQueries(filterOrPredicate).where((q) => q.enabled.value).toList();
    } else if (filterOrPredicate is bool Function(String key)) {
      queriesToRefetch = _queries.entries
          .where((e) =>
              filterOrPredicate(e.key) &&
              !e.value.isDisposed &&
              e.value.enabled.value)
          .map((e) => e.value)
          .toList();
    } else if (filterOrPredicate is bool Function(ZenQuery query)) {
      queriesToRefetch = _queries.values
          .where(
              (q) => !q.isDisposed && q.enabled.value && filterOrPredicate(q))
          .toList();
    } else {
      queriesToRefetch = [];
    }

    final futures = <Future>[];
    for (final q in queriesToRefetch) {
      futures.add(
        Future(() async {
          try {
            await q.refetch();
          } catch (e) {
            ZenLogger.logWarning(
              'Failed to refetch query ${q.queryKey}: $e',
            );
          }
        }),
      );
    }
    await Future.wait(futures);
    ZenLogger.logDebug('Refetched ${queriesToRefetch.length} queries');
  }

  /// Refetch all queries that carry [tag].
  Future<void> refetchQueriesByTag(String tag) async {
    final keys = _tagIndex[tag];
    if (keys == null || keys.isEmpty) return;

    final futures = <Future>[];
    for (final key in keys.toList()) {
      final query = _queries[key];
      if (query != null && !query.isDisposed) {
        futures.add(
          query.refetch().catchError((Object e) {
            ZenLogger.logWarning(// coverage:ignore-line
                'Failed to refetch query $key (tag: $tag): $e'); // coverage:ignore-line
          }),
        );
      }
    }
    await Future.wait(futures);
    ZenLogger.logDebug('Refetched ${futures.length} queries with tag: $tag');
  }

  /// Refetch all queries matching a glob-style [pattern].
  Future<void> refetchQueriesByPattern(String pattern) async {
    final matches = _matchPattern(pattern);
    final futures = <Future>[];
    for (final key in matches) {
      final query = _queries[key];
      if (query != null && !query.isDisposed) {
        futures.add(
          query.refetch().catchError((Object e) {
            ZenLogger.logWarning(// coverage:ignore-line
                'Failed to refetch query $key (pattern: $pattern): $e'); // coverage:ignore-line
          }),
        );
      }
    }
    await Future.wait(futures);
    ZenLogger.logDebug(
        'Refetched ${futures.length} queries matching pattern: $pattern');
  }

  // ---------------------------------------------------------------------------
  // Pattern matching
  // ---------------------------------------------------------------------------

  /// Returns all registered query keys matching the glob-style [pattern].
  /// Supports [*] as a wildcard at any position in the pattern.
  List<String> _matchPattern(String pattern) {
    if (!pattern.contains('*')) {
      return _queries.containsKey(pattern) ? [pattern] : [];
    }

    // Warn if the pattern is only wildcards — this will match every query in the cache.
    if (pattern.replaceAll('*', '').isEmpty) {
      ZenLogger.logWarning(
        'invalidateQueriesByPattern called with "$pattern" which matches ALL '
        'queries in the cache. If this is intentional, use ZenQueryCache.clear() instead.',
      );
    }

    final parts = pattern.split('*').map(RegExp.escape).join('.*');
    final regex = RegExp('^$parts' r'$');
    return _queries.keys.where((k) => regex.hasMatch(k)).toList();
  }

  /// Remove query from cache
  void removeQuery(Object queryKey) {
    final normalizedKey = QueryKey.normalize(queryKey);
    _cache[normalizedKey]?.expiryTimer?.cancel();
    _cache.remove(normalizedKey);
    _queries.remove(normalizedKey);
    _streamQueries.remove(normalizedKey);
    _pendingFetches.remove(normalizedKey);
    _unindexTags(normalizedKey);
    _scopeQueries.forEach((_, keys) => keys.remove(normalizedKey));
    _scopeQueries.removeWhere((_, keys) => keys.isEmpty);
    _scopeStreamQueries.forEach((_, keys) => keys.remove(normalizedKey));
    _scopeStreamQueries.removeWhere((_, keys) => keys.isEmpty);
  }

  /// Clear all queries and cache
  void clear() {
    for (final entry in _cache.values) {
      entry.expiryTimer?.cancel();
    }
    _cache.clear();
    _queries.clear();
    _streamQueries.clear();
    _pendingFetches.clear();
    _scopeQueries.clear();
    _scopeStreamQueries.clear();
    _tagIndex.clear();
    _retryWhenOnlineQueue.clear(); // Prevent stale query references after reset
  }

  /// Complete reset of cache state, network subscription, online status, and storage.
  /// Called automatically by `Zen.reset()`.
  void reset() {
    clear();
    _networkSubscription?.cancel();
    _networkSubscription = null;
    _isOnline = true;
    _storage = null;
  }

  /// Get comprehensive cache statistics
  Map<String, dynamic> getStats() {
    int globalQueries = 0;
    int scopedQueries = 0;

    // Count queries by checking if they're tracked in _scopeQueries
    final allScopedKeys = <String>{};
    for (final scopeKeys in _scopeQueries.values) {
      allScopedKeys.addAll(scopeKeys);
    }

    for (final key in _queries.keys) {
      if (allScopedKeys.contains(key)) {
        scopedQueries++;
      } else {
        globalQueries++;
      }
    }

    return {
      'total_queries': _queries.length,
      'stream_queries': _streamQueries.length,
      'global_queries': globalQueries,
      'scoped_queries': scopedQueries,
      'active_scopes': _scopeQueries.length,
      'loading': _queries.values.where((q) => q.isLoading.value).length,
      'success': _queries.values
          .where((q) => q.status.value == ZenQueryStatus.success)
          .length,
      'error': _queries.values
          .where((q) => q.status.value == ZenQueryStatus.error)
          .length,
      'stale': _queries.values.where((q) => q.isStale).length,
    };
  }

  /// Deduplicate concurrent fetches for the same query
  Future<T> deduplicateFetch<T>(
    String queryKey,
    Future<T> Function() fetcher,
  ) async {
    // Check if fetch is already in progress
    final pending = _pendingFetches[queryKey];
    if (pending != null) {
      return pending as Future<T>;
    }

    // Start new fetch
    final future = fetcher();
    _pendingFetches[queryKey] = future;

    try {
      final result = await future;
      return result;
    } finally {
      _pendingFetches.remove(queryKey);
    }
  }
}
