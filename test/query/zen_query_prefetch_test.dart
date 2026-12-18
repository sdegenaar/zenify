import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    Zen.init();
    Zen.testMode().clearQueryCache();
  });

  tearDown(() {
    Zen.reset();
  });

  group('ZenQueryCache.prefetch', () {
    test('fetches and caches data if cache is empty', () async {
      int fetchCount = 0;

      final result = await ZenQueryCache.instance.prefetch<String>(
        queryKey: 'prefetch-test',
        fetcher: () async {
          fetchCount++;
          return 'prefetched-data';
        },
      );

      expect(fetchCount, 1);
      expect(result, 'prefetched-data');

      // Verify it's in cache
      final cached =
          ZenQueryCache.instance.getCachedData<String>('prefetch-test');
      expect(cached, 'prefetched-data');
    });

    test('does NOT fetch if data is fresh', () async {
      // 1. Prime cache
      ZenQueryCache.instance.updateCache(
        'prefetch-test',
        'existing-data',
        DateTime.now(), // Fresh
      );

      int fetchCount = 0;

      final result = await ZenQueryCache.instance.prefetch<String>(
        queryKey: 'prefetch-test',
        fetcher: () async {
          fetchCount++;
          return 'new-data';
        },
        staleTime: const Duration(minutes: 5), // Data is definitely fresh
      );

      expect(fetchCount, 0);
      expect(result, 'existing-data');
      expect(ZenQueryCache.instance.getCachedData('prefetch-test'),
          'existing-data');
    });

    test('fetches if data is stale', () async {
      // 1. Prime cache with old data
      ZenQueryCache.instance.updateCache(
        'prefetch-test',
        'old-data',
        DateTime.now().subtract(const Duration(minutes: 10)),
      );

      int fetchCount = 0;

      await ZenQueryCache.instance.prefetch<String>(
        queryKey: 'prefetch-test',
        fetcher: () async {
          fetchCount++;
          return 'new-data';
        },
        staleTime: const Duration(minutes: 5), // Data is 10m old, so it's stale
      );

      expect(fetchCount, 1);
      expect(ZenQueryCache.instance.getCachedData('prefetch-test'), 'new-data');
    });

    test('handles errors gracefully', () async {
      // Should return null on error
      final result = await ZenQueryCache.instance.prefetch<String>(
        queryKey: 'error-test',
        fetcher: () async => throw Exception('Network error'),
      );

      expect(result, isNull);

      // Cache should be empty
      expect(ZenQueryCache.instance.getCachedData('error-test'), null);
    });

    test('deduplicates concurrent prefetches', () async {
      int fetchCount = 0;

      final future1 = ZenQueryCache.instance.prefetch<String>(
        queryKey: 'concurrent-test',
        fetcher: () async {
          fetchCount++;
          await Future.delayed(const Duration(milliseconds: 50));
          return 'data';
        },
      );

      final future2 = ZenQueryCache.instance.prefetch<String>(
        queryKey: 'concurrent-test',
        fetcher: () async {
          fetchCount++;
          return 'data';
        },
      );

      await Future.wait([future1, future2]);

      expect(fetchCount, 1);
    });

    test('syncs prefetched data to an active mounted ZenQuery', () async {
      final query = ZenQuery<String>(
        queryKey: 'prefetch-sync',
        fetcher: (_) async => 'initial',
        config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
      );

      final result = await ZenQueryCache.instance.prefetch<String>(
        queryKey: 'prefetch-sync',
        fetcher: () async => 'synced-value',
      );

      expect(result, 'synced-value');
      expect(query.data.value, 'synced-value');
      expect(query.status.value, ZenQueryStatus.success);
      query.dispose();
    });
  });

  group('ZenQueryCache.fetchQuery & ensureQueryData', () {
    test(
        'fetchQuery fetches, caches, syncs active query, and honors staleTime & force',
        () async {
      var calls = 0;
      final active = ZenQuery<String>(
        queryKey: ['users', 1],
        fetcher: (_) async => 'unused',
        config: const ZenQueryConfig(
          staleTime: Duration(minutes: 5),
          refetchOnMount: RefetchBehavior.never,
        ),
      );

      final first = await Zen.fetchQuery<String>(
        queryKey: ['users', 1],
        fetcher: () async {
          calls++;
          return 'Ada';
        },
        staleTime: const Duration(minutes: 5),
      );
      expect(first, 'Ada');
      expect(calls, 1);
      expect(active.data.value, 'Ada');

      // Fresh hit skips fetcher
      final cached = await Zen.fetchQuery<String>(
        queryKey: ['users', 1],
        fetcher: () async {
          calls++;
          return 'ShouldNotRun';
        },
        staleTime: const Duration(minutes: 5),
      );
      expect(cached, 'Ada');
      expect(calls, 1);

      // force: true bypasses freshness and updates cache + active query
      final forced = await Zen.fetchQuery<String>(
        queryKey: ['users', 1],
        fetcher: () async {
          calls++;
          return 'Grace';
        },
        staleTime: const Duration(minutes: 5),
        force: true,
      );
      expect(forced, 'Grace');
      expect(calls, 2);
      expect(active.data.value, 'Grace');

      // Recovers an errored ZenQuery cleanly (clears error and restores success status)
      final errored = ZenQuery<String>(
        queryKey: 'recover:err',
        fetcher: (_) async => throw Exception('offline'),
        config: const ZenQueryConfig(
          retryCount: 0,
          refetchOnMount: RefetchBehavior.never,
        ),
      );
      try {
        await errored.fetch();
      } catch (_) {}
      expect(errored.status.value, ZenQueryStatus.error);
      expect(errored.error.value, isNotNull);

      final recovered = await Zen.fetchQuery<String>(
        queryKey: 'recover:err',
        fetcher: () async => 'back-online',
      );
      expect(recovered, 'back-online');
      expect(errored.data.value, 'back-online');
      expect(errored.error.value, isNull);
      expect(errored.status.value, ZenQueryStatus.success);

      errored.dispose();
      active.dispose();
    });

    test(
        'fetchQuery deduplicates concurrent calls, rethrows errors, and handles nullable T & disposed container',
        () async {
      var calls = 0;
      final gate = Completer<String>();
      final f1 = ZenQueryCache.instance.fetchQuery<String>(
        queryKey: 'dedup:fetch',
        fetcher: () {
          calls++;
          return gate.future;
        },
      );
      final f2 = ZenQueryCache.instance.fetchQuery<String>(
        queryKey: 'dedup:fetch',
        fetcher: () async {
          calls++;
          return 'second';
        },
      );
      expect(Zen.activeFetches.value, greaterThan(0));
      gate.complete('shared');
      expect(await Future.wait([f1, f2]), ['shared', 'shared']);
      expect(calls, 1);
      expect(Zen.activeFetches.value, 0);

      // Rethrows error and decrements activeFetches
      await expectLater(
        Zen.fetchQuery<String>(
          queryKey: 'fail:fetch',
          fetcher: () async => throw StateError('fetch-boom'),
        ),
        throwsA(isA<StateError>()),
      );
      expect(Zen.activeFetches.value, 0);

      // Nullable T? cached null returns cleanly without refetching
      var nullableCalls = 0;
      final n1 = await Zen.fetchQuery<String?>(
        queryKey: 'nullable:key',
        fetcher: () async {
          nullableCalls++;
          return null;
        },
        staleTime: const Duration(minutes: 5),
      );
      final n2 = await Zen.fetchQuery<String?>(
        queryKey: 'nullable:key',
        fetcher: () async {
          nullableCalls++;
          return 'unexpected';
        },
        staleTime: const Duration(minutes: 5),
      );
      expect(n1, isNull);
      expect(n2, isNull);
      expect(nullableCalls, 1);

      // Disposed container returns fetched data safely without touching disposed cache
      final custom = ZenContainer(name: 'DisposedFetch');
      custom.queryCache.configureForTesting(useRealTimers: false);
      final disposedGate = Completer<String>();
      final inFlight = custom.fetchQuery<String>(
        queryKey: 'mid-dispose',
        fetcher: () => disposedGate.future,
      );
      custom.dispose();
      disposedGate.complete('late-data');
      expect(await inFlight, 'late-data');
    });

    test(
        'ensureQueryData returns cached immediately, supports revalidateIfStale, and fetches on miss',
        () async {
      final container = ZenContainer(name: 'EnsureContainer');
      container.queryCache.configureForTesting(useRealTimers: false);
      addTearDown(container.dispose);

      // Cache miss -> fetches & caches via fetchQuery
      var calls = 0;
      final first = await container.ensureQueryData<String>(
        queryKey: 'auth:me',
        fetcher: () async {
          calls++;
          return 'v1';
        },
      );
      expect(first, 'v1');
      expect(calls, 1);

      // Non-expired stale cache + revalidateIfStale: false -> immediate return, no fetch
      container.queryCache.updateCache(
        'auth:me',
        'stale-v1',
        DateTime.now().subtract(const Duration(minutes: 2)),
      );
      final immediate = await container.ensureQueryData<String>(
        queryKey: 'auth:me',
        staleTime: const Duration(seconds: 30),
        fetcher: () async {
          calls++;
          return 'should-not-run';
        },
      );
      expect(immediate, 'stale-v1');
      expect(calls, 1);

      // Non-expired stale cache + revalidateIfStale: true -> immediate return + background refresh
      final refreshDone = Completer<void>();
      final swr = await container.ensureQueryData<String>(
        queryKey: 'auth:me',
        staleTime: const Duration(seconds: 30),
        revalidateIfStale: true,
        fetcher: () async {
          calls++;
          refreshDone.complete();
          return 'refreshed-v2';
        },
      );
      expect(swr, 'stale-v1');
      await refreshDone.future;
      await Future<void>.delayed(Duration.zero);
      expect(calls, 2);
      expect(container.queryCache.getCachedData<String>('auth:me'),
          'refreshed-v2');

      // Fresh cache + revalidateIfStale: true -> no background fetch
      final fresh = await container.ensureQueryData<String>(
        queryKey: 'auth:me',
        staleTime: const Duration(minutes: 5),
        revalidateIfStale: true,
        fetcher: () async {
          calls++;
          return 'unused';
        },
      );
      expect(fresh, 'refreshed-v2');
      expect(calls, 2);

      // Zen static facade forwarder + error rethrow on miss
      await expectLater(
        Zen.ensureQueryData<String>(
          queryKey: 'missing:err',
          fetcher: () async => throw StateError('ensure-boom'),
        ),
        throwsA(isA<StateError>()),
      );
    });
  });
}
