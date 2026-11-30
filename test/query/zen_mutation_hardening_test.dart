// test/query/zen_mutation_hardening_test.dart
import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';
import '../widget_test_helpers.dart';

class _MemStorage implements ZenStorage {
  final Map<String, Map<String, dynamic>> data = {};

  @override
  Future<Map<String, dynamic>?> read(String key) async => data[key];

  @override
  Future<void> write(String key, Map<String, dynamic> value) async {
    data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    data.remove(key);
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

  group('ZenMutation hardening', () {
    test('offline queued mutation clears isLoading and error cleanly',
        () async {
      final net = StreamController<bool>.broadcast();
      Zen.setNetworkStream(net.stream);
      net.add(false);
      await Future.delayed(const Duration(milliseconds: 10));

      final m = ZenMutation<String, Map<String, dynamic>>(
        mutationKey: 'saveDraft',
        mutationFn: (_) async => 'ok',
      );
      // Eagerly touch isLoading to instantiate _isLoadingNotifier
      expect(m.isLoading.value, isFalse);

      final result = await m.mutate({'title': 'Draft'});
      expect(result, isNull);
      expect(m.isLoading.value, isFalse);
      expect(m.error.value, isNull);
      expect(m.status.value, ZenMutationStatus.queued);
      expect(m.isQueued, isTrue);
      expect(ZenMutationQueue.instance.pendingCount, 1);

      m.dispose();
      await net.close();
    });

    test(
        'ZenMutation.remove keeps live ZenQuery registered and supports rollback + future invalidation',
        () async {
      int fetches = 0;
      final query = ZenQuery<String>(
        queryKey: 'current_user',
        fetcher: (_) async => 'User-${++fetches}',
        config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
      );
      await query.fetch();
      expect(query.data.value, 'User-1');

      // Error case: clears optimistically then rolls back while keeping query registered
      Object? caughtErr;
      final failingLogout = ZenMutation.remove(
        queryKey: 'current_user',
        mutationFn: () async => throw Exception('server error'),
        onError: (e) => caughtErr = e,
      );
      await failingLogout.mutate(null);

      expect(caughtErr, isNotNull);
      expect(query.data.value, 'User-1');
      expect(
          ZenQueryCache.instance.getQuery<String>('current_user'), same(query));

      // Success case: clears cache and query data while keeping query registered
      Object? successCtx;
      final logout = ZenMutation.remove(
        queryKey: 'current_user',
        mutationFn: () async {},
        onSuccess: (ctx) => successCtx = ctx,
      );
      await logout.mutate(null);
      expect(successCtx, 'User-1');
      expect(query.data.value, isNull);
      expect(
          ZenQueryCache.instance.getCachedData<String>('current_user'), isNull);
      expect(
          ZenQueryCache.instance.getQuery<String>('current_user'), same(query));

      // Future invalidation still triggers refetch on the registered query
      ZenQueryCache.instance.invalidateQuery('current_user');
      await Future.delayed(const Duration(milliseconds: 20));
      expect(fetches, 2);
      expect(query.data.value, 'User-2');

      failingLogout.dispose();
      logout.dispose();
      query.dispose();
    });

    test(
        'optimistic factories roll back to empty cache when previous cache was absent',
        () async {
      final listKey = ['posts', 1];
      final listPut = ZenMutation.listPut<String>(
        queryKey: listKey,
        mutationFn: (_) async => throw Exception('fail'),
      );
      expect(listPut.mutationKey, '${QueryKey.normalize(listKey)}_listPut');
      await listPut.mutate('optimistic');
      expect(ZenQueryCache.instance.hasCachedData(listKey), isFalse);

      final listSet = ZenMutation.listSet<String>(
        queryKey: 'empty_list_set',
        mutationFn: (_) async => throw Exception('fail'),
        where: (a, b) => a == b,
      );
      await listSet.mutate('x');
      expect(ZenQueryCache.instance.hasCachedData('empty_list_set'), isFalse);

      final listRemove = ZenMutation.listRemove<String>(
        queryKey: 'empty_list_rm',
        mutationFn: (_) async => throw Exception('fail'),
        where: (a, b) => a == b,
      );
      await listRemove.mutate('x');
      expect(ZenQueryCache.instance.hasCachedData('empty_list_rm'), isFalse);

      final putM = ZenMutation.put<String>(
        queryKey: 'empty_put',
        mutationFn: (_) async => throw Exception('fail'),
      );
      await putM.mutate('optimistic');
      expect(ZenQueryCache.instance.hasCachedData('empty_put'), isFalse);

      bool setSuccess = false;
      Object? setErr;
      final setFail = ZenMutation.set<String>(
        queryKey: 'empty_set',
        mutationFn: (_) async => throw Exception('fail'),
        onError: (e, _) => setErr = e,
      );
      await setFail.mutate('optimistic');
      expect(setErr, isNotNull);
      expect(ZenQueryCache.instance.hasCachedData('empty_set'), isFalse);

      final setOk = ZenMutation.set<String>(
        queryKey: 'ok_set',
        mutationFn: (v) async => v,
        onSuccess: (_, __, ___) => setSuccess = true,
      );
      await setOk.mutate('saved');
      expect(setSuccess, isTrue);

      bool listSetSuccess = false;
      final listSetOk = ZenMutation.listSet<String>(
        queryKey: 'ok_list_set',
        mutationFn: (v) async => v,
        where: (a, b) => a == b,
        onSuccess: (_, __, ___) => listSetSuccess = true,
      );
      await listSetOk.mutate('item');
      expect(listSetSuccess, isTrue);

      bool listRemoveSuccess = false;
      final listRemoveOk = ZenMutation.listRemove<String>(
        queryKey: 'ok_list_rm',
        mutationFn: (_) async {},
        where: (a, b) => a == b,
        onSuccess: (_, __) => listRemoveSuccess = true,
      );
      await listRemoveOk.mutate('item');
      expect(listRemoveSuccess, isTrue);

      listPut.dispose();
      listSet.dispose();
      listRemove.dispose();
      putM.dispose();
      setFail.dispose();
      setOk.dispose();
      listSetOk.dispose();
      listRemoveOk.dispose();
    });

    testWidgets('ZenMutation<void, T>.when renders success state',
        (tester) async {
      final mutation = ZenMutation<void, String>(
        mutationFn: (_) async {},
      );

      await tester.pumpWidget(
        TestApp(
          home: mutation.when(
            idle: () => const Text('IDLE'),
            loading: () => const Text('LOADING'),
            success: (_) => const Text('DELETED'),
            error: (e) => Text('ERR: $e'),
          ),
        ),
      );

      expect(find.text('IDLE'), findsOneWidget);

      await mutation.mutate('post-1');
      await tester.pump();

      expect(find.text('DELETED'), findsOneWidget);
      mutation.dispose();

      // Non-nullable TData with success status and null data falls back safely to idle
      final nonNullable =
          ZenMutation<String, void>(mutationFn: (_) async => 'x');
      nonNullable.status.value = ZenMutationStatus.success;
      await tester.pumpWidget(
        TestApp(
          home: nonNullable.when(
            idle: () => const Text('FALLBACK_IDLE'),
            success: (v) => Text(v),
          ),
        ),
      );
      expect(find.text('FALLBACK_IDLE'), findsOneWidget);
      nonNullable.dispose();
    });

    test(
        'Zen.init replays persisted mutation queue when online and Zen.reset clears queue',
        () async {
      final storage = _MemStorage();
      final job = ZenMutationJob(
        id: 'startup-1',
        mutationKey: 'syncNote',
        action: ZenMutationAction.create,
        payload: {'text': 'hello'},
        createdAt: DateTime.now(),
      );
      // Simulate Map<dynamic, dynamic> returned by storage adapters like Hive
      await storage.write('zen_mutation_queue', {
        'queue': [
          {
            ...job.toJson(),
            'payload': <dynamic, dynamic>{'text': 'hello'},
          }
        ],
      });

      final decoded = ZenMutationJob.fromJson({
        ...job.toJson(),
        'payload': <dynamic, dynamic>{'text': 'hello'},
      });
      expect(decoded.payload['text'], 'hello');

      var replayedPayload = <String, dynamic>{};
      await Zen.init(
        storage: storage,
        registerDevTools: false,
        mutationHandlers: {
          'syncNote': (payload) async {
            replayedPayload = payload;
          },
        },
      );

      await Future.delayed(const Duration(milliseconds: 20));
      expect(replayedPayload['text'], 'hello');
      expect(ZenMutationQueue.instance.pendingCount, 0);

      // Queue an item and ensure Zen.reset() clears queue completely
      ZenMutationQueue.instance.add(job);
      expect(ZenMutationQueue.instance.pendingCount, 1);
      Zen.reset();
      expect(ZenMutationQueue.instance.pendingCount, 0);
    });

    test('ZenMutation reset() during retry backoff cancels timer cleanly',
        () async {
      int attempts = 0;
      final m = ZenMutation<String, void>(
        mutationFn: (_) async {
          attempts++;
          throw Exception('fail');
        },
        retryCount: 3,
        retryDelay: const Duration(seconds: 30),
        exponentialBackoff: false,
        retryWithJitter: false,
      );

      final fut = m.mutate(null);
      await Future.delayed(const Duration(milliseconds: 10));
      expect(attempts, 1);

      m.reset();
      expect(await fut, isNull);
      expect(attempts, 1);
      m.dispose();
    });
  });
}
