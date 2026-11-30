// lib/devtools/service_extensions.dart
import 'dart:convert';
import 'dart:developer' as developer;
import 'package:flutter/foundation.dart';
import '../core/zen_scope.dart';
import '../debug/zen_debug.dart';
import '../di/zen_di.dart';
import '../query/core/zen_query_cache.dart';
import '../query/core/zen_query_filter.dart';
import '../query/logic/zen_query.dart';
import '../query/logic/zen_stream_query.dart';
import '../query/queue/zen_mutation_queue.dart';
import '../utils/zen_scope_inspector.dart';

/// Service extensions for DevTools integration.
///
/// These extensions allow `zenify_devtools_extension` to query the running app
/// for scope hierarchy, queries, mutations, offline queue, and system metrics.
class ZenServiceExtensions {
  static bool _registered = false;

  /// All registered service extension method names.
  static const List<String> extensionNames = [
    'ext.zenify.getScopes',
    'ext.zenify.getQueries',
    'ext.zenify.getQueryStats',
    'ext.zenify.invalidateQuery',
    'ext.zenify.refetchQuery',
    'ext.zenify.cancelQuery',
    'ext.zenify.resetQuery',
    'ext.zenify.removeQuery',
    'ext.zenify.batchFilterAction',
    'ext.zenify.clearQueries',
    'ext.zenify.getMutations',
    'ext.zenify.getMutationQueue',
    'ext.zenify.replayMutationQueue',
    'ext.zenify.getStats',
    'ext.zenify.getMetrics',
  ];

  /// Register all Zenify service extensions.
  ///
  /// Call this once during app initialization, typically via `Zen.init()`.
  /// Only registers in debug mode — zero overhead in release builds.
  static void registerExtensions() {
    if (!kDebugMode || _registered) return;
    _registered = true;

    for (final name in extensionNames) {
      developer.registerExtension(name, handleExtension);
    }
  }

  /// Dispatches a DevTools service extension call and returns a JSON response.
  ///
  /// Exposed for unit testing so every extension endpoint and its serialized
  /// JSON schema can be verified without requiring a live VM Service connection.
  @visibleForTesting
  static Future<developer.ServiceExtensionResponse> handleExtension(
    String method,
    Map<String, String> parameters,
  ) async {
    try {
      final payload = await dispatch(method, parameters);
      return developer.ServiceExtensionResponse.result(jsonEncode(payload));
    } catch (e) {
      return developer.ServiceExtensionResponse.result(
        jsonEncode({'success': false, 'error': e.toString()}),
      );
    }
  }

  /// Core dispatcher returning structured JSON-encodable maps for each extension.
  @visibleForTesting
  static Future<Map<String, dynamic>> dispatch(
    String method,
    Map<String, String> parameters,
  ) async {
    switch (method) {
      case 'ext.zenify.getScopes':
        return {'scopes': buildScopeHierarchy()};

      case 'ext.zenify.getQueries':
        return {'queries': getQueryList()};

      case 'ext.zenify.getQueryStats':
        return {'stats': ZenQueryCache.instance.getStats()};

      case 'ext.zenify.invalidateQuery':
        final queryKey = parameters['queryKey'];
        if (queryKey != null) {
          for (final query in _findQueriesByKey(queryKey)) {
            query.invalidate();
          }
          for (final streamQuery in _findStreamQueriesByKey(queryKey)) {
            streamQuery.resubscribe();
          }
        }
        return {'success': true};

      case 'ext.zenify.refetchQuery':
        final queryKey = parameters['queryKey'];
        if (queryKey != null) {
          for (final query in _findQueriesByKey(queryKey)) {
            await query.refetch();
          }
          for (final streamQuery in _findStreamQueriesByKey(queryKey)) {
            streamQuery.resubscribe();
          }
        }
        return {'success': true};

      case 'ext.zenify.cancelQuery':
        final queryKey = parameters['queryKey'];
        if (queryKey != null) {
          final reason = parameters['reason'] ?? 'Cancelled from DevTools';
          for (final query in _findQueriesByKey(queryKey)) {
            query.cancel(reason);
          }
        }
        return {'success': true};

      case 'ext.zenify.resetQuery':
        final queryKey = parameters['queryKey'];
        if (queryKey != null) {
          for (final query in _findQueriesByKey(queryKey)) {
            query.reset();
          }
        }
        return {'success': true};

      case 'ext.zenify.removeQuery':
        final queryKey = parameters['queryKey'];
        if (queryKey != null) {
          final matches = _findQueriesByKey(queryKey);
          final streamMatches = _findStreamQueriesByKey(queryKey);
          if (matches.isEmpty && streamMatches.isEmpty) {
            ZenQueryCache.instance.removeQuery(queryKey);
          } else {
            for (final query in matches) {
              ZenQueryCache.instance.removeQuery(query.cacheKey);
            }
            for (final streamQuery in streamMatches) {
              ZenQueryCache.instance.removeQuery(streamQuery.cacheKey);
            }
          }
        }
        return {'success': true};

      case 'ext.zenify.batchFilterAction':
        final action = parameters['action'];
        final tag = parameters['tag'];
        final pattern = parameters['pattern'];

        final filter = ZenQueryFilter(
          queryKey: pattern,
          tags: tag != null ? [tag] : null,
        );

        switch (action) {
          case 'invalidate':
            ZenQueryCache.instance.invalidateQueries(filter);
            break;
          case 'refetch':
            await ZenQueryCache.instance.refetchQueries(filter);
            break;
          case 'cancel':
            ZenQueryCache.instance.cancelQueries(filter);
            break;
          case 'reset':
            ZenQueryCache.instance.resetQueries(filter);
            break;
          case 'remove':
            ZenQueryCache.instance.removeQueries(filter);
            break;
        }
        return {'success': true};

      case 'ext.zenify.clearQueries':
        ZenQueryCache.instance.clear();
        return {'success': true};

      case 'ext.zenify.getMutations':
        return {
          'mutations': {
            'isMutating': Zen.isMutating,
            'activeMutations': Zen.activeMutations.value,
            'queuedMutations': ZenMutationQueue.instance.pendingCount,
          },
        };

      case 'ext.zenify.getMutationQueue':
        final jobs = ZenMutationQueue.instance.pendingJobs
            .map((j) => {
                  'id': j.id,
                  'mutationKey': j.mutationKey,
                  'action': j.action.name,
                  'payload': j.payload,
                  'createdAt': j.createdAt.millisecondsSinceEpoch,
                  'retryCount': j.retryCount,
                })
            .toList();
        return {'queue': jobs};

      case 'ext.zenify.replayMutationQueue':
        await ZenMutationQueue.instance.process();
        return {'success': true};

      case 'ext.zenify.getStats':
        return {'stats': ZenDebug.getSystemStats()};

      case 'ext.zenify.getMetrics':
        return {'metrics': buildMetrics()};

      default:
        return {'error': 'Unknown extension method: $method'};
    }
  }

  /// Resolves queries by exact cache key or by matching unscoped `queryKey`
  /// (so DevTools actions work on both global and scoped queries).
  static List<ZenQuery> _findQueriesByKey(String queryKey) {
    final exact = ZenQueryCache.instance.getQuery(queryKey);
    if (exact != null && !exact.isDisposed) {
      return [exact];
    }
    return ZenQueryCache.instance
        .getAllQueries()
        .where((q) => !q.isDisposed && q.queryKey == queryKey)
        .toList();
  }

  /// Resolves stream queries by exact cache key or unscoped `queryKey`.
  static List<ZenStreamQuery> _findStreamQueriesByKey(String queryKey) {
    final exact = ZenQueryCache.instance.getStreamQuery(queryKey);
    if (exact != null && !exact.isDisposed) {
      return [exact];
    }
    return ZenQueryCache.instance
        .getAllStreamQueries()
        .where((q) => !q.isDisposed && q.queryKey == queryKey)
        .toList();
  }

  /// Build comprehensive metrics matching `ZenifyMetrics.fromJson`.
  @visibleForTesting
  static Map<String, dynamic> buildMetrics() {
    final allScopes = ZenDebug.allScopes;
    final queryStats = ZenQueryCache.instance.getStats();

    int totalControllers = 0;
    int totalServices = 0;

    for (final scope in allScopes) {
      if (scope.isDisposed) continue;
      final breakdown = ZenScopeInspector.getDependencyBreakdown(scope);
      totalControllers += (breakdown['controllers'] as List).length;
      totalServices += (breakdown['services'] as List).length;
    }

    return {
      'totalScopes': allScopes.length,
      'activeScopes': allScopes.where((s) => !s.isDisposed).length,
      'disposedScopes': allScopes.where((s) => s.isDisposed).length,
      'totalControllers': totalControllers,
      'totalServices': totalServices,
      'totalQueries': queryStats['total_queries'],
      'activeQueries': queryStats['total_queries'],
      'cachedQueries': queryStats['total_queries'],
      'globalQueries': queryStats['global_queries'],
      'scopedQueries': queryStats['scoped_queries'],
      'loadingQueries': queryStats['loading'],
      'errorQueries': queryStats['error'],
      'staleQueries': queryStats['stale'],
      'activeFetches': Zen.activeFetches.value,
      'isFetching': Zen.isFetching,
      'activeMutations': Zen.activeMutations.value,
      'isMutating': Zen.isMutating,
      'queuedMutations': ZenMutationQueue.instance.pendingCount,
    };
  }

  /// Get list of all queries and stream queries with their metadata matching `QueryCacheData.fromJson`.
  @visibleForTesting
  static List<Map<String, dynamic>> getQueryList() {
    final queries = ZenQueryCache.instance
        .getAllQueries()
        .where((q) => !q.isDisposed)
        .map(queryToMap);
    final streamQueries = ZenQueryCache.instance
        .getAllStreamQueries()
        .where((q) => !q.isDisposed)
        .map(streamQueryToMap);
    return [...queries, ...streamQueries];
  }

  /// Convert a [ZenStreamQuery] to a JSON-serializable map matching
  /// `QueryCacheData.fromJson` in `zenify_devtools_extension`.
  @visibleForTesting
  static Map<String, dynamic> streamQueryToMap(ZenStreamQuery query) {
    String? dataPreview;
    if (query.hasData && query.data.value != null) {
      final val = query.data.value;
      try {
        dataPreview = val.toString();
      } catch (_) {
        dataPreview = '<${val.runtimeType}>';
      }
    }

    final timestampMs = query.lastEventTime?.millisecondsSinceEpoch;

    return {
      'queryKey': query.queryKey,
      'status': query.status.value.name,
      'dataTimestamp': timestampMs,
      'lastFetch': timestampMs,
      'isStale': false,
      'isLoading': query.isLoading.value,
      'hasError': query.hasError,
      'errorMessage': query.error.value?.toString(),
      'fetchCount': 0,
      'scopeId': query.scope?.id,
      'tags': query.tags,
      'data': dataPreview,
      'fetchStatus': 'idle',
    };
  }

  /// Convert a typed [ZenQuery] to a JSON-serializable map matching
  /// `QueryCacheData.fromJson` in `zenify_devtools_extension`.
  @visibleForTesting
  static Map<String, dynamic> queryToMap(ZenQuery query) {
    String? dataPreview;
    if (query.hasData && query.data.value != null) {
      final val = query.data.value;
      try {
        dataPreview = val.toString();
      } catch (_) {
        dataPreview = '<${val.runtimeType}>';
      }
    }

    final timestampMs = query.lastFetchTime?.millisecondsSinceEpoch;

    return {
      'queryKey': query.queryKey,
      'status': query.status.value.name,
      'dataTimestamp': timestampMs,
      'lastFetch': timestampMs,
      'isStale': query.isStale,
      'isLoading': query.isLoading.value,
      'hasError': query.hasError,
      'errorMessage': query.error.value?.toString(),
      'fetchCount': query.fetchCount,
      'scopeId': query.scope?.id,
      'tags': query.tags,
      'data': dataPreview,
      'fetchStatus': query.fetchStatus.value.name,
    };
  }

  /// Build hierarchical scope tree starting from root scopes (including standalone
  /// `ZenProvider` root scopes).
  @visibleForTesting
  static List<Map<String, dynamic>> buildScopeHierarchy() {
    final allScopes = ZenDebug.allScopes;
    final rootScopes = allScopes.where((s) => s.parent == null).toList();
    return rootScopes.map(scopeToMap).toList();
  }

  /// Convert a scope and its children to a map recursively matching `ScopeData.fromJson`.
  @visibleForTesting
  static Map<String, dynamic> scopeToMap(ZenScope scope) {
    final breakdown = ZenScopeInspector.getDependencyBreakdown(scope);
    String kind = 'page';
    if (scope.parent == null) {
      kind = 'root';
    } else if (scope.name?.toLowerCase().contains('module') == true) {
      kind = 'module';
    }

    return {
      'id': scope.id,
      'name': scope.name ?? 'Unnamed',
      'kind': kind,
      'parentId': scope.parent?.id,
      'parentName': scope.parent?.name,
      'isDisposed': scope.isDisposed,
      'isRoot': scope.parent == null,
      'controllers': breakdown['controllers'] ?? [],
      'services': breakdown['services'] ?? [],
      'others': breakdown['others'] ?? [],
      'children': scope.childScopes.map(scopeToMap).toList(),
    };
  }
}
