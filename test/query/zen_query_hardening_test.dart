// test/query/zen_query_hardening_test.dart
import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';

class _TrackingStorage implements ZenStorage {
  final Map<String, Map<String, dynamic>> store = {};
  int writeCount = 0;

  @override
  Future<Map<String, dynamic>?> read(String key) async => store[key];

  @override
  Future<void> write(String key, Map<String, dynamic> data) async {
    writeCount++;
    store[key] = data;
  }

  @override
  Future<void> delete(String key) async {
    store.remove(key);
  }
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

  group('ZenQuery cancellation & retry hardening', () {
    test(
        'cancel() during retry delay aborts without firing extra retries or leaking timers',
        () async {
      int attempts = 0;
      final query = ZenQuery<String>(
        queryKey: 'cancel-retry',
        fetcher: (_) async {
          attempts++;
          throw Exception('boom');
        },
        config: const ZenQueryConfig(
          retryCount: 3,
          retryDelay: Duration(seconds: 30),
          exponentialBackoff: false,
          retryWithJitter: false,
          refetchOnMount: RefetchBehavior.never,
        ),
      );

      final future = query.fetch();
      await Future.delayed(const Duration(milliseconds: 10));
      expect(attempts, 1);

      query.cancel('abort');

      await expectLater(future, throwsA(isA<ZenCancellationException>()));
      await Future.delayed(const Duration(milliseconds: 20));
      expect(attempts, 1);
      expect(query.fetchStatus.value, ZenQueryFetchStatus.idle);
      query.dispose();
    });

    test(
        'reset() during retry delay aborts cleanly without firing extra retries',
        () async {
      int attempts = 0;
      final query = ZenQuery<String>(
        queryKey: 'reset-retry',
        fetcher: (_) async {
          attempts++;
          throw Exception('boom');
        },
        config: const ZenQueryConfig(
          retryCount: 3,
          retryDelay: Duration(seconds: 30),
          exponentialBackoff: false,
          retryWithJitter: false,
          refetchOnMount: RefetchBehavior.never,
        ),
      );

      final future = query.fetch();
      await Future.delayed(const Duration(milliseconds: 10));
      expect(attempts, 1);

      query.reset();

      await expectLater(future, throwsA(isA<ZenCancellationException>()));
      expect(attempts, 1);
      expect(query.status.value, ZenQueryStatus.idle);
      expect(query.fetchCount, 0);
      query.dispose();
    });

    test(
        'invalidate() does not leak unhandled errors when background refetch fails',
        () async {
      final query = ZenQuery<String>(
        queryKey: 'inv-fail',
        fetcher: (_) async => throw Exception('offline'),
        config: const ZenQueryConfig(
          retryCount: 0,
          refetchOnMount: RefetchBehavior.never,
        ),
      );

      query.invalidate();
      await Future.delayed(const Duration(milliseconds: 20));
      expect(query.hasError, isTrue);
      query.dispose();
    });
  });

  group('ZenQuery SWR, scoped cache isolation & persistence', () {
    test(
        'SWR on remount returns cached data immediately and refetches if stale',
        () async {
      // Seed cache with a stale but non-expired entry (2m old, staleTime=1m, cacheTime=5m)
      final staleTimestamp =
          DateTime.now().subtract(const Duration(minutes: 2));
      ZenQueryCache.instance
          .updateCache('swr-key', 'stale-data', staleTimestamp);

      int fetches = 0;
      final query = ZenQuery<String>(
        queryKey: 'swr-key',
        fetcher: (_) async {
          fetches++;
          return 'fresh-data';
        },
        config: const ZenQueryConfig(
          staleTime: Duration(minutes: 1),
          refetchOnMount: RefetchBehavior.ifStale,
        ),
      );

      // Immediately has cached stale data
      expect(query.data.value, 'stale-data');

      // Background SWR refetch runs automatically
      await Future.delayed(const Duration(milliseconds: 20));
      expect(fetches, 1);
      expect(query.data.value, 'fresh-data');
      query.dispose();
    });

    test(
        'scoped queries isolate cache entries and clearScope removes cache and tags',
        () async {
      final scopeA = Zen.createScope(name: 'ScopeA');
      final scopeB = Zen.createScope(name: 'ScopeB');

      final queryA = scopeA.putQuery<String>(
        queryKey: 'profile',
        tag: 'profile-a',
        tags: ['profile-tag'],
        fetcher: (_) async => 'User A',
        config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
      );
      final queryB = scopeB.putCachedQuery<String>(
        queryKey: 'profile',
        tag: 'profile-b',
        tags: ['profile-tag'],
        fetcher: (_) async => 'User B',
      );

      await queryA.fetch();
      await queryB.fetch();

      expect(ZenQueryCache.instance.getCachedData<String>(queryA.cacheKey),
          'User A');
      expect(ZenQueryCache.instance.getCachedData<String>(queryB.cacheKey),
          'User B');
      expect(scopeA.find<ZenQuery<String>>(tag: 'profile-a'), same(queryA));
      expect(scopeB.find<ZenQuery<String>>(tag: 'profile-b'), same(queryB));

      // clearScope cleans cache entry and tag index for scopeA only
      ZenQueryCache.instance.clearScope(scopeA.id);
      expect(ZenQueryCache.instance.getCachedData<String>(queryA.cacheKey),
          isNull);
      expect(ZenQueryCache.instance.getCachedData<String>(queryB.cacheKey),
          'User B');
      expect(ZenQueryCache.instance.getKeysByTag('profile-tag'),
          [queryB.cacheKey]);

      scopeA.dispose();
      scopeB.dispose();
    });

    test(
        'hydrate preserves original timestamp and does not re-persist to storage',
        () async {
      final storage = _TrackingStorage();
      final originalTime = DateTime.now().subtract(const Duration(minutes: 3));
      storage.store['persisted-user'] = {
        'data': {'name': 'Bob'},
        'timestamp': originalTime.millisecondsSinceEpoch,
        'version': 1,
      };

      final config = ZenQueryConfig<Map<String, dynamic>>(
        persist: true,
        storage: storage,
        staleTime: const Duration(minutes: 1),
        cacheTime: const Duration(hours: 1),
        fromJson: (j) => j,
        toJson: (d) => d,
      );

      final hydrated =
          await ZenQueryCache.instance.hydrate<Map<String, dynamic>>(
        'persisted-user',
        config,
      );

      expect(hydrated, {'name': 'Bob'});
      expect(storage.writeCount, 0);
      expect(
        ZenQueryCache.instance
            .getTimestamp('persisted-user')
            ?.millisecondsSinceEpoch,
        originalTime.millisecondsSinceEpoch,
      );
    });

    test(
        'refetchQuery refetches registered query and setQueriesData skips mismatched types',
        () async {
      int calls = 0;
      final strQuery = ZenQuery<String>(
        queryKey: 'mixed:str',
        tags: ['mixed'],
        fetcher: (_) async => 's${++calls}',
        config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
      );
      final intQuery = ZenQuery<int>(
        queryKey: 'mixed:int',
        tags: ['mixed'],
        fetcher: (_) async => 100,
        config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
      );

      await strQuery.fetch();
      await intQuery.fetch();

      await ZenQueryCache.instance.refetchQuery('mixed:str');
      expect(calls, 2);

      // Batch update only String queries under tag 'mixed' — must skip intQuery safely
      ZenQueryCache.instance.setQueriesData<String>(
        const ZenQueryFilter(tags: ['mixed']),
        (old) => '${old ?? ''}-updated',
      );
      expect(strQuery.data.value, 's2-updated');
      expect(intQuery.data.value, 100);

      // Cache-only mismatched entry is also skipped cleanly
      ZenQueryCache.instance.updateCache('mixed:onlyint', 999, DateTime.now());
      ZenQueryCache.instance.setQueriesData<String>(
        const ZenQueryFilter(queryKey: 'mixed:*'),
        (old) => '${old ?? ''}-2',
      );
      expect(ZenQueryCache.instance.getCachedData<int>('mixed:onlyint'), 999);

      strQuery.dispose();
      intQuery.dispose();
    });

    testWidgets(
        'ZenQueryCache focus refetch still works after Zen.reset() + Zen.init()',
        (tester) async {
      Zen.reset();
      await Zen.init(registerDevTools: false);
      ZenQueryCache.instance.configureForTesting(useRealTimers: false);

      int fetches = 0;
      final query = ZenQuery<String>(
        queryKey: 'focus-after-reset',
        fetcher: (_) async => 'run-${++fetches}',
        config: const ZenQueryConfig(
          staleTime: Duration.zero,
          refetchOnMount: RefetchBehavior.never,
          refetchOnFocus: RefetchBehavior.always,
        ),
      );
      await query.fetch();
      expect(fetches, 1);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(fetches, 2);

      query.dispose();
    });

    test(
        'ZenQuery.select syncs fetchStatus, isPlaceholderData, and notifies update listeners',
        () async {
      final source = ZenQuery<Map<String, dynamic>>(
        queryKey: 'select-src',
        fetcher: (_) async => {'name': 'Alice'},
        config: const ZenQueryConfig(
          placeholderData: {'name': 'Placeholder'},
          refetchOnMount: RefetchBehavior.never,
        ),
      );

      final selected = source.select<String>((m) => m['name'] as String);
      int updateCalls = 0;
      selected.addUpdateListener('sel', () => updateCalls++);

      expect(selected.data.value, 'Placeholder');
      expect(selected.isPlaceholderData.value, isTrue);

      await source.fetch();
      expect(selected.data.value, 'Alice');
      expect(selected.isPlaceholderData.value, isFalse);
      expect(selected.fetchStatus.value, ZenQueryFetchStatus.idle);
      expect(updateCalls, greaterThan(0));

      selected.dispose();
      source.dispose();
    });
  });

  group('ZenStreamQuery lifecycle handling', () {
    testWidgets(
        'handles all AppLifecycleState transitions with autoPauseOnBackground true and false',
        (tester) async {
      final controller1 = StreamController<int>.broadcast();
      final controller2 = StreamController<int>.broadcast();

      final autoPauseStream = ZenStreamQuery<int>(
        queryKey: 'stream-autopause',
        streamFn: () => controller1.stream,
        config: const ZenQueryConfig(autoPauseOnBackground: true),
      );
      final noPauseStream = ZenStreamQuery<int>(
        queryKey: 'stream-nopause',
        streamFn: () => controller2.stream,
        config: const ZenQueryConfig(autoPauseOnBackground: false),
      );

      for (final state in [
        AppLifecycleState.paused,
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.detached,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }

      // After resuming, events still flow
      controller1.add(42);
      controller2.add(99);
      await tester.pump();

      expect(autoPauseStream.data.value, 42);
      expect(noPauseStream.data.value, 99);

      autoPauseStream.dispose();
      noPauseStream.dispose();
      await controller1.close();
      await controller2.close();
    });
  });
}
