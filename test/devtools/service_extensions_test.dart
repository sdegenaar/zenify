// test/devtools/service_extensions_test.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';

class _TestService extends ZenService {}

class _TestController extends ZenController {}

class _ThrowingToString {
  @override
  String toString() => throw StateError('cannot stringify');
}

void main() {
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await Zen.init(registerDevTools: false);
    ZenQueryCache.instance.configureForTesting(useRealTimers: false);
  });

  tearDown(() {
    Zen.reset();
  });

  group('ZenServiceExtensions', () {
    test('registerExtensions is idempotent', () {
      ZenServiceExtensions.registerExtensions();
      ZenServiceExtensions.registerExtensions();
      expect(ZenServiceExtensions.extensionNames, isNotEmpty);
    });

    test(
        'ext.zenify.getScopes returns root, child, and standalone scopes with accurate service/controller breakdown',
        () async {
      Zen.put(_TestService());
      Zen.put(_TestController());
      final moduleScope = Zen.rootScope.createChild(name: 'AuthModule');
      moduleScope.put(_TestController());
      moduleScope.createChild(name: 'LoginPage');
      final standaloneScope = ZenScope(name: 'StandaloneProviderScope');
      standaloneScope.put(_TestService());

      final response = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getScopes',
        const {},
      );
      final decoded = jsonDecode(response.result!) as Map<String, dynamic>;
      final scopes = decoded['scopes'] as List<dynamic>;

      expect(scopes.length, greaterThanOrEqualTo(2));
      final rootJson = scopes.firstWhere(
        (s) => (s as Map<String, dynamic>)['name'] == 'RootScope',
      ) as Map<String, dynamic>;

      expect(rootJson['kind'], 'root');
      expect(rootJson['isRoot'], true);
      expect(rootJson['services'], contains('_TestService'));
      expect(rootJson['controllers'], contains('_TestController'));
      expect(rootJson['controllers'], isNot(contains('_TestService')));

      final children = rootJson['children'] as List<dynamic>;
      final authJson = children.firstWhere(
        (s) => (s as Map<String, dynamic>)['name'] == 'AuthModule',
      ) as Map<String, dynamic>;
      expect(authJson['kind'], 'module');
      final pageJson =
          (authJson['children'] as List<dynamic>).first as Map<String, dynamic>;
      expect(pageJson['kind'], 'page');
      expect(pageJson['parentName'], 'AuthModule');

      final standaloneJson = scopes.firstWhere(
        (s) => (s as Map<String, dynamic>)['name'] == 'StandaloneProviderScope',
      ) as Map<String, dynamic>;
      expect(standaloneJson['services'], contains('_TestService'));

      standaloneScope.dispose();
    });

    test(
        'ext.zenify.getQueries returns exact QueryCacheData JSON schema without NoSuchMethodError',
        () async {
      final scope = Zen.createScope(name: 'FeedScope');
      final globalQuery = ZenQuery<String>(
        queryKey: 'users:current',
        fetcher: (_) async => 'Alice',
        tags: ['user', 'profile'],
        config: const ZenQueryConfig(
          staleTime: Duration(minutes: 5),
          refetchOnMount: RefetchBehavior.never,
        ),
      );
      await globalQuery.fetch();

      final scopedQuery = ZenQuery<_ThrowingToString>(
        queryKey: 'feed:items',
        scope: scope,
        fetcher: (_) async => _ThrowingToString(),
        config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
      );
      await scopedQuery.fetch();

      final errorQuery = ZenQuery<String>(
        queryKey: 'orders:1',
        fetcher: (_) async => throw Exception('503 Service Unavailable'),
        config: const ZenQueryConfig(
          retryCount: 0,
          refetchOnMount: RefetchBehavior.never,
        ),
      );
      try {
        await errorQuery.fetch();
      } catch (_) {}

      final response = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getQueries',
        const {},
      );
      final decoded = jsonDecode(response.result!) as Map<String, dynamic>;
      final queries =
          (decoded['queries'] as List<dynamic>).cast<Map<String, dynamic>>();

      final userMap =
          queries.firstWhere((q) => q['queryKey'] == 'users:current');
      expect(userMap['status'], 'success');
      expect(userMap['fetchStatus'], 'idle');
      expect(userMap['dataTimestamp'], isA<int>());
      expect(userMap['lastFetch'], userMap['dataTimestamp']);
      expect(userMap['isStale'], false);
      expect(userMap['isLoading'], false);
      expect(userMap['hasError'], false);
      expect(userMap['errorMessage'], isNull);
      expect(userMap['fetchCount'], 1);
      expect(userMap['scopeId'], isNull);
      expect(userMap['tags'], ['user', 'profile']);
      expect(userMap['data'], 'Alice');

      final feedMap = queries.firstWhere((q) => q['queryKey'] == 'feed:items');
      expect(feedMap['scopeId'], scope.id);
      expect(feedMap['data'], '<_ThrowingToString>');

      final errMap = queries.firstWhere((q) => q['queryKey'] == 'orders:1');
      expect(errMap['status'], 'error');
      expect(errMap['hasError'], true);
      expect(errMap['errorMessage'], contains('503 Service Unavailable'));

      globalQuery.dispose();
      errorQuery.dispose();
      scope.dispose();
    });

    test('query action extensions work for global and scoped queries',
        () async {
      final scope = Zen.createScope(name: 'ActionScope');
      int globalCalls = 0;
      int scopedCalls = 0;

      final globalQuery = ZenQuery<String>(
        queryKey: 'action:global',
        tags: ['batch'],
        fetcher: (_) async => 'v${++globalCalls}',
        config: const ZenQueryConfig(
          staleTime: Duration(hours: 1),
          refetchOnMount: RefetchBehavior.never,
        ),
      );
      final scopedQuery = ZenQuery<String>(
        queryKey: 'action:scoped',
        scope: scope,
        tags: ['batch'],
        fetcher: (_) async => 's${++scopedCalls}',
        config: const ZenQueryConfig(
          staleTime: Duration(hours: 1),
          refetchOnMount: RefetchBehavior.never,
        ),
      );
      await globalQuery.fetch();
      await scopedQuery.fetch();

      // getQueryStats
      final statsRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getQueryStats',
        const {},
      );
      final statsJson = jsonDecode(statsRes.result!) as Map<String, dynamic>;
      expect((statsJson['stats'] as Map)['total_queries'], 2);

      // refetchQuery on scoped query via unscoped queryKey
      await ZenServiceExtensions.handleExtension(
        'ext.zenify.refetchQuery',
        {'queryKey': 'action:scoped'},
      );
      expect(scopedCalls, 2);

      // invalidateQuery
      await ZenServiceExtensions.handleExtension(
        'ext.zenify.invalidateQuery',
        {'queryKey': 'action:global'},
      );
      await Future.delayed(const Duration(milliseconds: 10));
      expect(globalCalls, 2);

      // cancelQuery on in-flight fetch
      final pending = Completer<String>();
      final inflight = ZenQuery<String>(
        queryKey: 'action:cancel',
        fetcher: (token) => pending.future,
        config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
      );
      final fut = inflight.fetch();
      await ZenServiceExtensions.handleExtension(
        'ext.zenify.cancelQuery',
        {'queryKey': 'action:cancel', 'reason': 'user clicked cancel'},
      );
      pending.complete('late');
      await expectLater(fut, throwsA(isA<ZenCancellationException>()));

      // resetQuery
      await ZenServiceExtensions.handleExtension(
        'ext.zenify.resetQuery',
        {'queryKey': 'action:global'},
      );
      expect(globalQuery.status.value, ZenQueryStatus.idle);

      // batchFilterAction: invalidate, refetch, cancel, reset, remove
      for (final action in ['invalidate', 'refetch', 'cancel', 'reset']) {
        await ZenServiceExtensions.handleExtension(
          'ext.zenify.batchFilterAction',
          {'action': action, 'tag': 'batch'},
        );
      }

      // removeQuery (existing scoped and missing key)
      await ZenServiceExtensions.handleExtension(
        'ext.zenify.removeQuery',
        {'queryKey': 'action:scoped'},
      );
      await ZenServiceExtensions.handleExtension(
        'ext.zenify.removeQuery',
        {'queryKey': 'nonexistent:key'},
      );

      await ZenServiceExtensions.handleExtension(
        'ext.zenify.batchFilterAction',
        {'action': 'remove', 'pattern': 'action:*'},
      );
      expect(ZenQueryCache.instance.getQuery('action:global'), isNull);

      // clearQueries
      await ZenServiceExtensions.handleExtension(
        'ext.zenify.clearQueries',
        const {},
      );
      expect(ZenQueryCache.instance.queries, isEmpty);

      globalQuery.dispose();
      inflight.dispose();
      scope.dispose();
    });

    test('mutation, queue, stats, metrics, and unknown method extensions work',
        () async {
      Zen.put(_TestService());
      Zen.put(_TestController());

      var replayed = false;
      ZenMutationQueue.instance.registerHandlers({
        'saveProfile': (_) async {
          replayed = true;
        },
      });
      ZenMutationQueue.instance.add(ZenMutationJob(
        id: 'job-1',
        mutationKey: 'saveProfile',
        action: ZenMutationAction.update,
        payload: {'name': 'Alice'},
        createdAt: DateTime.now(),
      ));

      final mutRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getMutations',
        const {},
      );
      final mutJson = (jsonDecode(mutRes.result!) as Map)['mutations']
          as Map<String, dynamic>;
      expect(mutJson['isMutating'], false);
      expect(mutJson['queuedMutations'], 1);

      final queueRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getMutationQueue',
        const {},
      );
      final queueList =
          (jsonDecode(queueRes.result!) as Map)['queue'] as List<dynamic>;
      expect(queueList.length, 1);
      expect((queueList.first as Map)['mutationKey'], 'saveProfile');

      await ZenServiceExtensions.handleExtension(
        'ext.zenify.replayMutationQueue',
        const {},
      );
      expect(replayed, true);
      expect(ZenMutationQueue.instance.pendingCount, 0);

      final statsRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getStats',
        const {},
      );
      expect((jsonDecode(statsRes.result!) as Map)['stats'], isA<Map>());

      final metricsRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getMetrics',
        const {},
      );
      final metrics = (jsonDecode(metricsRes.result!) as Map)['metrics']
          as Map<String, dynamic>;
      expect(metrics['totalServices'], 1);
      expect(metrics['totalControllers'], 1);

      final unknownRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.unknown',
        const {},
      );
      expect((jsonDecode(unknownRes.result!) as Map)['error'],
          contains('Unknown extension method'));
    });

    test('handleExtension catches dispatch errors and returns JSON error map',
        () async {
      final failingQuery = ZenQuery<String>(
        queryKey: 'fail:refetch',
        fetcher: (_) async => throw StateError('network down'),
        config: const ZenQueryConfig(
          retryCount: 0,
          refetchOnMount: RefetchBehavior.never,
        ),
      );

      final response = await ZenServiceExtensions.handleExtension(
        'ext.zenify.refetchQuery',
        {'queryKey': 'fail:refetch'},
      );
      final decoded = jsonDecode(response.result!) as Map<String, dynamic>;
      expect(decoded['success'], false);
      expect(decoded['error'], contains('network down'));

      failingQuery.dispose();
    });

    test(
        'aggregates all 15 endpoints across custom ZenContainers (v2.0.0 schema)',
        () async {
      // Ensure untouched global is skipped when custom containers exist
      Zen.reset();
      final c1 = ZenContainer(name: 'AppA', rootScopeName: 'AppARoot');
      final c2 = ZenContainer(name: 'AppB', rootScopeName: 'AppBRoot');
      c1.queryCache.configureForTesting(useRealTimers: false);
      c2.queryCache.configureForTesting(useRealTimers: false);

      c1.put(_TestService());
      c1.put(_TestController());
      c2.put(_TestService());
      final c2Standalone = ZenScope(name: 'C2Standalone', container: c2);
      c2Standalone.put(_TestController());

      var q1Fetches = 0;
      var q2Fetches = 0;
      final q1 = ZenQuery<String>(
        queryKey: 'alpha:item',
        container: c1,
        tags: ['multi'],
        fetcher: (_) async => 'a${++q1Fetches}',
        config: const ZenQueryConfig(
          staleTime: Duration(hours: 1),
          refetchOnMount: RefetchBehavior.never,
        ),
      );
      final q2 = ZenQuery<String>(
        queryKey: 'beta:item',
        container: c2,
        tags: ['multi'],
        fetcher: (_) async => 'b${++q2Fetches}',
        config: const ZenQueryConfig(
          staleTime: Duration(hours: 1),
          refetchOnMount: RefetchBehavior.never,
        ),
      );
      await q1.fetch();
      await q2.fetch();

      // 1. getScopes
      final scopesRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getScopes',
        const {},
      );
      final scopes =
          (jsonDecode(scopesRes.result!) as Map)['scopes'] as List<dynamic>;
      final scopeNames =
          scopes.map((s) => (s as Map<String, dynamic>)['name']).toList();
      expect(scopeNames, containsAll(['AppARoot', 'AppBRoot', 'C2Standalone']));
      expect(scopeNames, isNot(contains('RootScope')));

      // 2. getQueries
      final queriesRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getQueries',
        const {},
      );
      final queries =
          ((jsonDecode(queriesRes.result!) as Map)['queries'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
      expect(
        queries.map((q) => q['queryKey']),
        containsAll(['alpha:item', 'beta:item']),
      );

      // 3. getQueryStats
      final qStatsRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getQueryStats',
        const {},
      );
      final qStats = (jsonDecode(qStatsRes.result!) as Map)['stats']
          as Map<String, dynamic>;
      expect(qStats['total_queries'], 2);

      // 4. refetchQuery & 5. invalidateQuery targeting queries across containers
      await ZenServiceExtensions.handleExtension(
        'ext.zenify.refetchQuery',
        {'queryKey': 'beta:item'},
      );
      expect(q2Fetches, 2);

      await ZenServiceExtensions.handleExtension(
        'ext.zenify.invalidateQuery',
        {'queryKey': 'alpha:item'},
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(q1Fetches, 2);

      // 6. cancelQuery & 7. resetQuery & 8. removeQuery
      final pending = Completer<String>();
      final qInflight = ZenQuery<String>(
        queryKey: 'gamma:cancel',
        container: c2,
        fetcher: (_) => pending.future,
        config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
      );
      final fut = qInflight.fetch();
      await ZenServiceExtensions.handleExtension(
        'ext.zenify.cancelQuery',
        {'queryKey': 'gamma:cancel'},
      );
      pending.complete('late');
      await expectLater(fut, throwsA(isA<ZenCancellationException>()));

      await ZenServiceExtensions.handleExtension(
        'ext.zenify.resetQuery',
        {'queryKey': 'alpha:item'},
      );
      expect(q1.status.value, ZenQueryStatus.idle);

      // 9. batchFilterAction
      await ZenServiceExtensions.handleExtension(
        'ext.zenify.batchFilterAction',
        {'action': 'invalidate', 'tag': 'multi'},
      );

      await ZenServiceExtensions.handleExtension(
        'ext.zenify.removeQuery',
        {'queryKey': 'beta:item'},
      );
      expect(c2.queryCache.getQuery('beta:item'), isNull);

      // 10-12. getMutations, getMutationQueue, replayMutationQueue
      var c1Replayed = false;
      var c2Replayed = false;
      c1.mutationQueue.registerHandlers({'m1': (_) async => c1Replayed = true});
      c2.mutationQueue.registerHandlers({'m2': (_) async => c2Replayed = true});
      c1.mutationQueue.add(ZenMutationJob(
        id: 'c1-j1',
        mutationKey: 'm1',
        action: ZenMutationAction.create,
        payload: {'a': 1},
        createdAt: DateTime.now(),
      ));
      c2.mutationQueue.add(ZenMutationJob(
        id: 'c2-j1',
        mutationKey: 'm2',
        action: ZenMutationAction.update,
        payload: {'b': 2},
        createdAt: DateTime.now(),
      ));

      final mutRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getMutations',
        const {},
      );
      final mutData = (jsonDecode(mutRes.result!) as Map)['mutations']
          as Map<String, dynamic>;
      expect(mutData['queuedMutations'], 2);

      final qRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getMutationQueue',
        const {},
      );
      final queueItems =
          (jsonDecode(qRes.result!) as Map)['queue'] as List<dynamic>;
      expect(queueItems.length, 2);

      await ZenServiceExtensions.handleExtension(
        'ext.zenify.replayMutationQueue',
        const {},
      );
      expect(c1Replayed, true);
      expect(c2Replayed, true);

      // 13. getStats & 14. getMetrics
      final statsRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getStats',
        const {},
      );
      final sysStats = (jsonDecode(statsRes.result!) as Map)['stats']
          as Map<String, dynamic>;
      expect(sysStats['totalScopes'], 3);

      final metricsRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getMetrics',
        const {},
      );
      final metrics = (jsonDecode(metricsRes.result!) as Map)['metrics']
          as Map<String, dynamic>;
      expect(metrics['totalServices'], 2);
      expect(metrics['totalControllers'], 2);

      // 15. clearQueries
      await ZenServiceExtensions.handleExtension(
        'ext.zenify.clearQueries',
        const {},
      );
      expect(c1.queryCache.queries, isEmpty);
      expect(c2.queryCache.queries, isEmpty);

      q1.dispose();
      q2.dispose();
      qInflight.dispose();
      c2Standalone.dispose();
      c1.dispose();
      c2.dispose();
    });

    test(
        'DevTools v3 getContainers, getOverrides, containerId filtering & additive container metadata',
        () async {
      final c1 = ZenContainer(
        name: 'AlphaApp',
        overrides: [
          ZenOverride.value<String>('val-override', tag: 'k1'),
          ZenOverride.lazy<int>(() => 7, tag: 'k2'),
          ZenOverride.scoped<double>((_) => 3.14, tag: 'k3'),
        ],
      );
      final c2 = ZenContainer(
        name: 'BetaApp',
        overrides: [
          ZenOverride.value<bool>(true, tag: 'flag'),
        ],
      );
      c1.queryCache.configureForTesting(useRealTimers: false);
      c2.queryCache.configureForTesting(useRealTimers: false);

      // Consume only k1 on c1; leave k2 and k3 unused
      expect(c1.find<String>(tag: 'k1'), 'val-override');
      c2.put<_TestService>(_TestService());

      final q1 = ZenQuery<String>(
        queryKey: 'alpha:q',
        container: c1,
        fetcher: (_) async => 'a',
        config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
      );
      final q2 = ZenQuery<String>(
        queryKey: 'beta:q',
        container: c2,
        fetcher: (_) async => 'b',
        config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
      );
      final sc = StreamController<int>.broadcast();
      final sq1 = ZenStreamQuery<int>(
        queryKey: 'alpha:stream',
        container: c1,
        streamFn: () => sc.stream,
      );
      c1.mutationQueue.add(
        ZenMutationJob(
          id: 'job-alpha',
          mutationKey: 'm:alpha',
          action: ZenMutationAction.create,
          payload: {'x': 1},
          createdAt: DateTime.now(),
        ),
      );

      // 1. ext.zenify.getContainers (unfiltered + direct helpers)
      final directContainers = ZenServiceExtensions.buildContainers();
      expect(directContainers.any((c) => c['id'] == c1.id), isTrue);
      expect(ZenServiceExtensions.buildMetrics()['totalQueries'], 2);
      expect(ZenServiceExtensions.getQueryList().length, 3);
      expect(ZenServiceExtensions.buildScopeHierarchy(), isNotEmpty);

      final containersRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getContainers',
        const {},
      );
      final containersList = (jsonDecode(containersRes.result!)
          as Map)['containers'] as List<dynamic>;
      final c1Summary = containersList.firstWhere(
        (c) => (c as Map<String, dynamic>)['id'] == c1.id,
      ) as Map<String, dynamic>;
      expect(c1Summary['name'], 'AlphaApp');
      expect(c1Summary['isGlobal'], isFalse);
      expect(c1Summary['queryCount'], 1);
      expect(c1Summary['streamQueryCount'], 1);
      expect(c1Summary['queuedMutations'], 1);
      expect(c1Summary['overrideCount'], 3);
      expect(c1Summary['unusedOverrideCount'], 2);
      expect(c1Summary['observerCount'], 0);

      // 2. ext.zenify.getOverrides (unfiltered + direct helper + containerId filter)
      final directOverrides = ZenServiceExtensions.buildOverrides();
      expect(directOverrides.length, 4);

      final ovRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getOverrides',
        {'containerId': c1.id},
      );
      final ovList =
          (jsonDecode(ovRes.result!) as Map)['overrides'] as List<dynamic>;
      expect(ovList, hasLength(3));
      final byKey = {
        for (final item in ovList)
          (item as Map<String, dynamic>)['overrideKey'] as String: item,
      };
      expect(byKey['String:k1']!['kind'], 'value');
      expect(byKey['String:k1']!['consumed'], isTrue);
      expect(byKey['String:k1']!['containerName'], 'AlphaApp');
      expect(byKey['int:k2']!['kind'], 'lazy');
      expect(byKey['int:k2']!['consumed'], isFalse);
      expect(byKey['double:k3']!['kind'], 'scoped');
      expect(byKey['double:k3']!['consumed'], isFalse);

      // 3. containerId filter on getScopes, getQueries, getMutationQueue & additive metadata
      final scopesRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getScopes',
        {'containerId': c2.id},
      );
      final scopesList =
          (jsonDecode(scopesRes.result!) as Map)['scopes'] as List<dynamic>;
      expect(scopesList, hasLength(1));
      expect((scopesList.first as Map)['containerId'], c2.id);
      expect((scopesList.first as Map)['containerName'], 'BetaApp');

      final queriesRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getQueries',
        {'containerId': c1.id},
      );
      final queriesList =
          (jsonDecode(queriesRes.result!) as Map)['queries'] as List<dynamic>;
      expect(queriesList, hasLength(2)); // q1 + sq1
      expect(
        queriesList.every((q) => (q as Map)['containerId'] == c1.id),
        isTrue,
      );
      expect(
        queriesList.every((q) => (q as Map)['containerName'] == 'AlphaApp'),
        isTrue,
      );

      final queueRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getMutationQueue',
        {'containerId': c1.id},
      );
      final queueList =
          (jsonDecode(queueRes.result!) as Map)['queue'] as List<dynamic>;
      expect(queueList, hasLength(1));
      expect((queueList.first as Map)['containerId'], c1.id);
      expect((queueList.first as Map)['containerName'], 'AlphaApp');

      final metricsRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getMetrics',
        {'containerId': c1.id},
      );
      final metrics = (jsonDecode(metricsRes.result!) as Map)['metrics']
          as Map<String, dynamic>;
      expect(metrics['totalQueries'], 1);

      q1.dispose();
      q2.dispose();
      sq1.dispose();
      await sc.close();
      c1.dispose();
      c2.dispose();
    });
  });
}
