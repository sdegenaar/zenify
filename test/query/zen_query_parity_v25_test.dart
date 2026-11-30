// test/query/zen_query_parity_v25_test.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';

class _ThrowingStreamValue {
  @override
  String toString() => throw StateError('cannot stringify stream payload');
}

void main() {
  late StreamController<bool> network;

  setUp(() async {
    await Zen.init(registerDevTools: false);
    ZenQueryCache.instance.configureForTesting(useRealTimers: false);
    network = StreamController<bool>.broadcast();
    Zen.setNetworkStream(network.stream);
  });

  tearDown(() async {
    await network.close();
    Zen.reset();
  });

  group('ZenInfiniteQuery v2.5 parity', () {
    test('supports tags and enabled flag', () async {
      var fetches = 0;
      final q = ZenInfiniteQuery<String>(
        queryKey: 'feed:tagged',
        tags: const ['feed', 'posts'],
        enabled: false,
        initialPageParam: 1,
        infiniteFetcher: (p, _) async {
          fetches++;
          return 'page-$p';
        },
        getNextPageParam: (_, __) => null,
      );

      expect(ZenQueryCache.instance.getQueriesByTag('feed'), contains(q));
      expect(fetches, 0);

      q.enabled.value = true;
      await Future.delayed(const Duration(milliseconds: 20));
      expect(fetches, 1);
      expect(q.data.value, ['page-1']);
      q.dispose();
    });

    test(
        'fetchNextPage and fetchPreviousPage retry with backoff and pause when offline',
        () async {
      var nextAttempts = 0;
      var prevAttempts = 0;

      final q = ZenInfiniteQuery<String>(
        queryKey: 'feed:retry',
        initialPageParam: 2,
        config: const ZenQueryConfig(
          retryCount: 2,
          retryDelay: Duration(milliseconds: 1),
          exponentialBackoff: false,
          retryWithJitter: false,
          refetchOnMount: RefetchBehavior.never,
        ),
        infiniteFetcher: (param, _) async {
          if (param == 3) {
            nextAttempts++;
            if (nextAttempts < 2) throw Exception('transient next');
          }
          if (param == 1) {
            prevAttempts++;
            if (prevAttempts < 2) throw Exception('transient prev');
          }
          return 'page-$param';
        },
        getNextPageParam: (last, all) => last == 'page-2' ? 3 : null,
        getPreviousPageParam: (first, all) => first == 'page-2' ? 1 : null,
      );

      await q.fetch();
      expect(q.data.value, ['page-2']);

      // Retry succeeds for next page
      await q.fetchNextPage();
      expect(nextAttempts, 2);
      expect(q.data.value, ['page-2', 'page-3']);
      expect(q.fetchStatus.value, ZenQueryFetchStatus.idle);

      // Retry succeeds for previous page
      await q.fetchPreviousPage();
      expect(prevAttempts, 2);
      expect(q.data.value, ['page-1', 'page-2', 'page-3']);
      expect(q.fetchStatus.value, ZenQueryFetchStatus.idle);

      q.dispose();
    });

    test('fetchNextPage pauses cleanly when offline before or mid-fetch',
        () async {
      final q = ZenInfiniteQuery<String>(
        queryKey: 'feed:offline',
        initialPageParam: 1,
        config: const ZenQueryConfig(
          retryCount: 1,
          retryDelay: Duration(milliseconds: 1),
          refetchOnMount: RefetchBehavior.never,
        ),
        infiniteFetcher: (param, _) async {
          if (param == 2) {
            // Simulate dropping offline mid-request
            network.add(false);
            await Future.delayed(Duration.zero);
            throw Exception('socket closed');
          }
          return 'page-$param';
        },
        getNextPageParam: (last, all) => all.length + 1,
      );

      await q.fetch();

      // Drop offline mid-request
      await q.fetchNextPage();
      expect(q.fetchStatus.value, ZenQueryFetchStatus.paused);
      expect(q.error.value, isNull);

      // Subsequent call while already offline immediately pauses
      await q.fetchNextPage();
      expect(q.fetchStatus.value, ZenQueryFetchStatus.paused);

      q.dispose();
    });

    test('cancelling or disposing during page retry backoff aborts immediately',
        () async {
      var prevAttempts = 0;
      var nextAttempts = 0;
      final q = ZenInfiniteQuery<String>(
        queryKey: 'feed:cancel-retry',
        initialPageParam: 2,
        config: const ZenQueryConfig(
          retryCount: 3,
          retryDelay: Duration(seconds: 30),
          exponentialBackoff: false,
          retryWithJitter: false,
          refetchOnMount: RefetchBehavior.never,
        ),
        infiniteFetcher: (param, _) async {
          if (param == 1) {
            prevAttempts++;
            throw Exception('always fails prev');
          }
          if (param == 3) {
            nextAttempts++;
            throw Exception('always fails next');
          }
          return 'page-$param';
        },
        getNextPageParam: (last, _) => last == 'page-2' ? 3 : null,
        getPreviousPageParam: (first, _) => first == 'page-2' ? 1 : null,
      );

      await q.fetch();
      final prevFut = q.fetchPreviousPage();
      final nextFut = q.fetchNextPage();
      await Future.delayed(const Duration(milliseconds: 10));
      q.dispose();
      await Future.wait([prevFut, nextFut]);
      expect(prevAttempts, 1);
      expect(nextAttempts, 1);
    });

    test('failed fetch(force: true) preserves existing pages and cursors',
        () async {
      var failRefresh = false;
      final q = ZenInfiniteQuery<String>(
        queryKey: 'feed:preserve-cursors',
        initialPageParam: 1,
        config: const ZenQueryConfig(
          retryCount: 0,
          refetchOnMount: RefetchBehavior.never,
        ),
        infiniteFetcher: (param, _) async {
          if (failRefresh && param == 1) {
            throw Exception('refresh failed');
          }
          return 'page-$param';
        },
        getNextPageParam: (last, all) => all.length < 3 ? all.length + 1 : null,
      );

      await q.fetch();
      await q.fetchNextPage();
      expect(q.data.value, ['page-1', 'page-2']);
      expect(q.hasNextPage.value, true);

      failRefresh = true;
      await expectLater(q.fetch(force: true), throwsException);

      // Existing data and next-page cursor are preserved!
      expect(q.data.value, ['page-1', 'page-2']);
      expect(q.hasNextPage.value, true);

      // Can still paginate page 3!
      await q.fetchNextPage();
      expect(q.data.value, ['page-1', 'page-2', 'page-3']);
      expect(q.hasNextPage.value, false);

      // reset() restores pagination cursors and clears pages
      q.reset();
      expect(q.data.value, isNull);
      expect(q.hasNextPage.value, true);
      expect(q.hasPreviousPage.value, false);
      expect(q.isFetchingNextPage.value, false);

      // cancel() aborts an in-flight fetchNextPage cleanly
      failRefresh = false;
      final pending = Completer<String>();
      final cancelQ = ZenInfiniteQuery<String>(
        queryKey: 'feed:cancel-page',
        initialPageParam: 1,
        config: const ZenQueryConfig(
          retryCount: 0,
          refetchOnMount: RefetchBehavior.never,
        ),
        infiniteFetcher: (param, _) =>
            param == 1 ? Future.value('page-1') : pending.future,
        getNextPageParam: (last, all) => all.length < 2 ? 2 : null,
      );
      await cancelQ.fetch();
      final nextFut = cancelQ.fetchNextPage();
      expect(cancelQ.isFetchingNextPage.value, true);
      cancelQ.cancel('navigated away');
      expect(cancelQ.isFetchingNextPage.value, false);
      expect(cancelQ.fetchStatus.value, ZenQueryFetchStatus.idle);
      pending.complete('late');
      await nextFut;
      expect(cancelQ.data.value, ['page-1']);

      cancelQ.dispose();
      q.dispose();
    });
  });

  group('ZenStreamQuery Object keys, ZenQueryCache & DevTools visibility', () {
    test(
        'accepts Object keys and tags, mirrors events to cache, and resubscribes on invalidation',
        () async {
      var subscribeCount = 0;
      final controllers = <StreamController<String>>[];

      final sq = ZenStreamQuery<String>(
        queryKey: ['chat', 'room-1'],
        tags: const ['chat', 'realtime'],
        initialData: 'welcome',
        streamFn: () {
          subscribeCount++;
          final ctrl = StreamController<String>.broadcast();
          controllers.add(ctrl);
          return ctrl.stream;
        },
      );

      final expectedKey = QueryKey.normalize(['chat', 'room-1']);
      expect(sq.queryKey, expectedKey);
      expect(subscribeCount, 1);
      expect(ZenQueryCache.instance.getStreamQuery<String>(['chat', 'room-1']),
          sq);
      expect(ZenQueryCache.instance.getCachedData<String>(['chat', 'room-1']),
          'welcome');
      expect(ZenQueryCache.instance.getStats()['stream_queries'], 1);

      controllers.last.add('hello');
      await Future.delayed(Duration.zero);
      expect(
          ZenQueryCache.instance.getCachedData<String>(expectedKey), 'hello');
      expect(sq.lastEventTime, isNotNull);

      // invalidateQuery resubscribes
      ZenQueryCache.instance.invalidateQuery(['chat', 'room-1']);
      expect(subscribeCount, 2);

      // invalidateQueries(null) resubscribes
      ZenQueryCache.instance.invalidateQueries();
      expect(subscribeCount, 3);

      // invalidateQueries(ZenQueryFilter) resubscribes
      ZenQueryCache.instance.invalidateQueries(
        const ZenQueryFilter(tags: ['chat']),
      );
      expect(subscribeCount, 4);

      // invalidateQueries(key predicate) resubscribes
      ZenQueryCache.instance.invalidateQueries((String k) => k == expectedKey);
      expect(subscribeCount, 5);

      // invalidateQueriesByTag resubscribes
      ZenQueryCache.instance.invalidateQueriesByTag('realtime');
      expect(subscribeCount, 6);

      sq.dispose();
      for (final c in controllers) {
        await c.close();
      }
      expect(ZenQueryCache.instance.getStreamQuery(expectedKey), isNull);
    });

    test(
        'scoped stream queries are cleared by clearScope and exposed in DevTools',
        () async {
      final scope = Zen.createScope(name: 'ChatScope');
      var subscribeCount = 0;
      final ctrl = StreamController<_ThrowingStreamValue>.broadcast();

      final scopedStream = ZenStreamQuery<_ThrowingStreamValue>(
        queryKey: ['room', 7],
        scope: scope,
        tags: const ['scoped-stream'],
        streamFn: () {
          subscribeCount++;
          return ctrl.stream;
        },
      );

      ctrl.add(_ThrowingStreamValue());
      await Future.delayed(Duration.zero);

      // DevTools ext.zenify.getQueries returns active stream queries with safe toString fallback
      final listRes = await ZenServiceExtensions.handleExtension(
        'ext.zenify.getQueries',
        const {},
      );
      final queries =
          ((jsonDecode(listRes.result!) as Map)['queries'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
      final roomKey = QueryKey.normalize(['room', 7]);
      final streamEntry = queries.firstWhere((q) => q['queryKey'] == roomKey);
      expect(streamEntry['scopeId'], scope.id);
      expect(streamEntry['tags'], ['scoped-stream']);
      expect(streamEntry['data'], '<_ThrowingStreamValue>');
      expect(streamEntry['fetchStatus'], 'idle');

      // DevTools invalidateQuery & refetchQuery resubscribe scoped stream via unscoped key
      await ZenServiceExtensions.handleExtension(
        'ext.zenify.invalidateQuery',
        {'queryKey': roomKey},
      );
      expect(subscribeCount, 2);

      await ZenServiceExtensions.handleExtension(
        'ext.zenify.refetchQuery',
        {'queryKey': roomKey},
      );
      expect(subscribeCount, 3);

      // DevTools removeQuery works on global stream too
      final globalStream = ZenStreamQuery<String>(
        queryKey: 'global:stream',
        streamFn: () => const Stream.empty(),
      );
      await ZenServiceExtensions.handleExtension(
        'ext.zenify.removeQuery',
        {'queryKey': 'global:stream'},
      );
      expect(ZenQueryCache.instance.getStreamQuery('global:stream'), isNull);
      globalStream.dispose();

      // clearScope disposes scoped stream query and clears cache
      ZenQueryCache.instance.clearScope(scope.id);
      expect(scopedStream.isDisposed, true);
      expect(ZenQueryCache.instance.getAllStreamQueries(), isEmpty);

      await ctrl.close();
      scope.dispose();
    });
  });
}
