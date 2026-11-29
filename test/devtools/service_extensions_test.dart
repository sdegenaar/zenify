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
  });
}
