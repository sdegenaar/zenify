// lib/devtools/service_extensions.dart
import 'dart:convert';
import 'dart:developer' as developer;
import 'package:flutter/foundation.dart';
import '../core/zen_container.dart';
import '../core/zen_override.dart';
import '../core/zen_scope.dart';
import '../debug/zen_system_stats.dart';
import '../query/core/zen_query_filter.dart';
import '../query/logic/zen_query.dart';
import '../query/logic/zen_stream_query.dart';
import '../utils/zen_scope_inspector.dart';

/// Service extensions for DevTools integration.
///
/// Aggregates all active [ZenContainer]s (both [ZenContainer.global] and
/// `ZenRootScope`-owned containers) for `zenify_devtools_extension` `v3.0.0`
/// (container switcher, override inspector, and per-container filtering) while
/// preserving 100% wire/schema compatibility with `v2.0.0`.
class ZenServiceExtensions {
  static bool _registered = false;

  /// All registered service extension method names.
  static const List<String> extensionNames = [
    'ext.zenify.getContainers',
    'ext.zenify.getOverrides',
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

  static List<ZenContainer> _targetContainers({String? containerId}) {
    final active = ZenContainer.activeContainers;
    if (containerId == null || containerId.isEmpty) {
      return active;
    }
    return active.where((c) => c.id == containerId).toList();
  }

  /// Register all Zenify service extensions.
  ///
  /// Call this once during app initialization, typically via `Zen.init()` or
  /// `ZenRootScope`. Only registers in debug mode — zero overhead in release builds.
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
    final containers = _targetContainers(
      containerId: parameters['containerId'],
    );

    switch (method) {
      case 'ext.zenify.getContainers':
        return {'containers': buildContainers(containers: containers)};

      case 'ext.zenify.getOverrides':
        return {'overrides': buildOverrides(containers: containers)};

      case 'ext.zenify.getScopes':
        return {'scopes': buildScopeHierarchy(containers: containers)};

      case 'ext.zenify.getQueries':
        return {'queries': getQueryList(containers: containers)};

      case 'ext.zenify.getQueryStats':
        return {'stats': _aggregateQueryStats(containers)};

      case 'ext.zenify.invalidateQuery':
        final queryKey = parameters['queryKey'];
        if (queryKey != null) {
          for (final query in _findQueriesByKey(containers, queryKey)) {
            query.invalidate();
          }
          for (final streamQuery
              in _findStreamQueriesByKey(containers, queryKey)) {
            streamQuery.resubscribe();
          }
        }
        return {'success': true};

      case 'ext.zenify.refetchQuery':
        final queryKey = parameters['queryKey'];
        if (queryKey != null) {
          for (final query in _findQueriesByKey(containers, queryKey)) {
            await query.refetch();
          }
          for (final streamQuery
              in _findStreamQueriesByKey(containers, queryKey)) {
            streamQuery.resubscribe();
          }
        }
        return {'success': true};

      case 'ext.zenify.cancelQuery':
        final queryKey = parameters['queryKey'];
        if (queryKey != null) {
          final reason = parameters['reason'] ?? 'Cancelled from DevTools';
          for (final query in _findQueriesByKey(containers, queryKey)) {
            query.cancel(reason);
          }
        }
        return {'success': true};

      case 'ext.zenify.resetQuery':
        final queryKey = parameters['queryKey'];
        if (queryKey != null) {
          for (final query in _findQueriesByKey(containers, queryKey)) {
            query.reset();
          }
        }
        return {'success': true};

      case 'ext.zenify.removeQuery':
        final queryKey = parameters['queryKey'];
        if (queryKey != null) {
          final matches = _findQueriesByKey(containers, queryKey);
          final streamMatches = _findStreamQueriesByKey(containers, queryKey);
          if (matches.isEmpty && streamMatches.isEmpty) {
            for (final container in containers) {
              container.queryCache.removeQuery(queryKey);
            }
          } else {
            for (final query in matches) {
              query.container.queryCache.removeQuery(query.cacheKey);
            }
            for (final streamQuery in streamMatches) {
              streamQuery.container.queryCache
                  .removeQuery(streamQuery.cacheKey);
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

        for (final container in containers) {
          switch (action) {
            case 'invalidate':
              container.queryCache.invalidateQueries(filter);
              break;
            case 'refetch':
              await container.queryCache.refetchQueries(filter);
              break;
            case 'cancel':
              container.queryCache.cancelQueries(filter);
              break;
            case 'reset':
              container.queryCache.resetQueries(filter);
              break;
            case 'remove':
              container.queryCache.removeQueries(filter);
              break;
          }
        }
        return {'success': true};

      case 'ext.zenify.clearQueries':
        for (final container in containers) {
          container.queryCache.clear();
        }
        return {'success': true};

      case 'ext.zenify.getMutations':
        var activeCount = 0;
        var queuedCount = 0;
        for (final container in containers) {
          activeCount += container.activeMutations.value;
          queuedCount += container.mutationQueue.pendingCount;
        }
        return {
          'mutations': {
            'isMutating': activeCount > 0,
            'activeMutations': activeCount,
            'queuedMutations': queuedCount,
          },
        };

      case 'ext.zenify.getMutationQueue':
        final jobs = <Map<String, dynamic>>[];
        for (final container in containers) {
          for (final j in container.mutationQueue.pendingJobs) {
            jobs.add({
              'id': j.id,
              'mutationKey': j.mutationKey,
              'action': j.action.name,
              'payload': j.payload,
              'createdAt': j.createdAt.millisecondsSinceEpoch,
              'retryCount': j.retryCount,
              'containerId': container.id,
              'containerName': container.name,
            });
          }
        }
        return {'queue': jobs};

      case 'ext.zenify.replayMutationQueue':
        for (final container in containers) {
          await container.mutationQueue.process();
        }
        return {'success': true};

      case 'ext.zenify.getStats':
        return {'stats': ZenSystemStats.getStatsForContainers(containers)};

      case 'ext.zenify.getMetrics':
        return {'metrics': buildMetrics(containers: containers)};

      default:
        return {'error': 'Unknown extension method: $method'};
    }
  }

  static Map<String, dynamic> _aggregateQueryStats(
    List<ZenContainer> containers,
  ) {
    var totalQueries = 0;
    var streamQueries = 0;
    var globalQueries = 0;
    var scopedQueries = 0;
    var activeScopes = 0;
    var loading = 0;
    var success = 0;
    var error = 0;
    var stale = 0;

    for (final container in containers) {
      final stats = container.queryCache.getStats();
      totalQueries += stats['total_queries'] as int;
      streamQueries += stats['stream_queries'] as int;
      globalQueries += stats['global_queries'] as int;
      scopedQueries += stats['scoped_queries'] as int;
      activeScopes += stats['active_scopes'] as int;
      loading += stats['loading'] as int;
      success += stats['success'] as int;
      error += stats['error'] as int;
      stale += stats['stale'] as int;
    }

    return {
      'total_queries': totalQueries,
      'stream_queries': streamQueries,
      'global_queries': globalQueries,
      'scoped_queries': scopedQueries,
      'active_scopes': activeScopes,
      'loading': loading,
      'success': success,
      'error': error,
      'stale': stale,
    };
  }

  /// Resolves queries by exact cache key or by matching unscoped `queryKey`
  /// across all active containers.
  static List<ZenQuery> _findQueriesByKey(
    List<ZenContainer> containers,
    String queryKey,
  ) {
    final results = <ZenQuery>[];
    for (final container in containers) {
      final exact = container.queryCache.getQuery(queryKey);
      if (exact != null && !exact.isDisposed) {
        results.add(exact);
        continue;
      }
      results.addAll(
        container.queryCache
            .getAllQueries()
            .where((q) => !q.isDisposed && q.queryKey == queryKey),
      );
    }
    return results;
  }

  /// Resolves stream queries by exact cache key or unscoped `queryKey`
  /// across all active containers.
  static List<ZenStreamQuery> _findStreamQueriesByKey(
    List<ZenContainer> containers,
    String queryKey,
  ) {
    final results = <ZenStreamQuery>[];
    for (final container in containers) {
      final exact = container.queryCache.getStreamQuery(queryKey);
      if (exact != null && !exact.isDisposed) {
        results.add(exact);
        continue;
      }
      results.addAll(
        container.queryCache
            .getAllStreamQueries()
            .where((q) => !q.isDisposed && q.queryKey == queryKey),
      );
    }
    return results;
  }

  /// Build summary list of active [ZenContainer]s for DevTools v3 container
  /// switching and diagnostics.
  @visibleForTesting
  static List<Map<String, dynamic>> buildContainers({
    List<ZenContainer>? containers,
  }) {
    final targets = containers ?? _targetContainers();
    return targets
        .map(
          (container) => {
            'id': container.id,
            'name': container.name,
            'isGlobal': identical(container, ZenContainer.global),
            'scopeCount': container.allScopes.length,
            'queryCount': container.queryCache
                .getAllQueries()
                .where((q) => !q.isDisposed)
                .length,
            'streamQueryCount': container.queryCache
                .getAllStreamQueries()
                .where((q) => !q.isDisposed)
                .length,
            'activeFetches': container.activeFetches.value,
            'activeMutations': container.activeMutations.value,
            'queuedMutations': container.mutationQueue.pendingCount,
            'overrideCount': container.overrides.length,
            'unusedOverrideCount': container.unusedOverrides.length,
            'observerCount': container.observers.length,
          },
        )
        .toList();
  }

  /// Build override inspection list across active containers (consumed vs.
  /// unused, with kind and optional tag).
  @visibleForTesting
  static List<Map<String, dynamic>> buildOverrides({
    List<ZenContainer>? containers,
  }) {
    final targets = containers ?? _targetContainers();
    final results = <Map<String, dynamic>>[];

    for (final container in targets) {
      for (final override in container.overrides) {
        results.add({
          'containerId': container.id,
          'containerName': container.name,
          'overrideKey': override.overrideKey,
          'targetType': override.targetType.toString(),
          'tag': override.tag,
          'kind': override.kind,
          'consumed': container.isOverrideConsumed(override.overrideKey),
        });
      }
    }

    return results;
  }

  /// Build comprehensive metrics matching `ZenifyMetrics.fromJson`.
  @visibleForTesting
  static Map<String, dynamic> buildMetrics({
    List<ZenContainer>? containers,
  }) {
    final targets = containers ?? _targetContainers();
    final allScopes = <ZenScope>[];
    var activeFetches = 0;
    var activeMutations = 0;
    var queuedMutations = 0;

    for (final container in targets) {
      for (final scope in container.allScopes) {
        if (!allScopes.contains(scope)) {
          allScopes.add(scope);
        }
      }
      activeFetches += container.activeFetches.value;
      activeMutations += container.activeMutations.value;
      queuedMutations += container.mutationQueue.pendingCount;
    }

    final queryStats = _aggregateQueryStats(targets);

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
      'activeFetches': activeFetches,
      'isFetching': activeFetches > 0,
      'activeMutations': activeMutations,
      'isMutating': activeMutations > 0,
      'queuedMutations': queuedMutations,
    };
  }

  /// Get list of all queries and stream queries with their metadata matching `QueryCacheData.fromJson`.
  @visibleForTesting
  static List<Map<String, dynamic>> getQueryList({
    List<ZenContainer>? containers,
  }) {
    final targets = containers ?? _targetContainers();
    final results = <Map<String, dynamic>>[];

    for (final container in targets) {
      results.addAll(
        container.queryCache
            .getAllQueries()
            .where((q) => !q.isDisposed)
            .map(queryToMap),
      );
      results.addAll(
        container.queryCache
            .getAllStreamQueries()
            .where((q) => !q.isDisposed)
            .map(streamQueryToMap),
      );
    }

    return results;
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
      'containerId': query.container.id,
      'containerName': query.container.name,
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
      'containerId': query.container.id,
      'containerName': query.container.name,
    };
  }

  /// Build hierarchical scope tree starting from root scopes across all active containers.
  @visibleForTesting
  static List<Map<String, dynamic>> buildScopeHierarchy({
    List<ZenContainer>? containers,
  }) {
    final targets = containers ?? _targetContainers();
    final rootScopes = <ZenScope>[];

    for (final container in targets) {
      for (final scope in container.allScopes) {
        if (scope.parent == null && !rootScopes.contains(scope)) {
          rootScopes.add(scope);
        }
      }
    }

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
      'containerId': scope.container.id,
      'containerName': scope.container.name,
    };
  }
}
