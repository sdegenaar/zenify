// test/core/zen_container_test.dart
import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';

class _TestService extends ZenService {
  final String label;
  bool disposedFlag = false;
  _TestService(this.label);

  @override
  void onClose() {
    disposedFlag = true;
    super.onClose();
  }
}

class _LifecycleCtrl extends ZenController {
  int pauseCount = 0;
  int resumeCount = 0;
  int hiddenCount = 0;
  int inactiveCount = 0;
  int detachedCount = 0;

  @override
  void onPause() {
    super.onPause();
    pauseCount++;
  }

  @override
  void onResume() {
    super.onResume();
    resumeCount++;
  }

  @override
  void onHidden() {
    super.onHidden();
    hiddenCount++;
  }

  @override
  void onInactive() {
    super.onInactive();
    inactiveCount++;
  }

  @override
  void onDetached() {
    super.onDetached();
    detachedCount++;
  }
}

class _ThrowingInitCtrl extends ZenController {
  @override
  void onInit() {
    super.onInit();
    throw StateError('boom in onInit');
  }
}

class _ChildTrackingCtrl extends ZenController {
  bool childCreated = false;
  @override
  void onInit() {
    super.onInit();
    childCreated = true;
  }
}

class _CoreModule extends ZenModule {
  final List<String> log;
  _CoreModule(this.log);

  @override
  String get name => 'CoreModule';

  @override
  void register(ZenScope scope) {
    log.add('register:Core');
    scope.put<String>('core-value', tag: 'core');
  }

  @override
  Future<void> onInit(ZenScope scope) async {
    log.add('init:Core');
  }
}

class _FeatureModule extends ZenModule {
  final List<String> log;
  final ZenModule core;
  _FeatureModule(this.log, this.core);

  @override
  String get name => 'FeatureModule';

  @override
  List<ZenModule> get dependencies => [core];

  @override
  void register(ZenScope scope) {
    log.add('register:Feature');
    final coreVal = scope.find<String>(tag: 'core');
    scope.put<String>('feature-uses-$coreVal', tag: 'feature');
  }

  @override
  Future<void> onInit(ZenScope scope) async {
    log.add('init:Feature');
  }
}

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    Zen.reset();
    ZenConfig.logLevel = ZenLogLevel.none;
  });

  tearDown(() {
    Zen.reset();
  });

  group('ZenContainer lifecycle & active registry', () {
    test('creates isolated container, initializes, and throws after dispose',
        () async {
      final storage = InMemoryStorage();
      final net = StreamController<bool>(); // single-subscription stream
      var replayed = false;

      final container = ZenContainer(
        name: 'AppA',
        id: 'app-a',
        rootScopeName: 'AppARoot',
      );

      expect(container.name, 'AppA');
      expect(container.id, 'app-a');
      expect(container.isDisposed, false);
      expect(container.rootScope.name, 'AppARoot');
      expect(container.rootScope.container, same(container));

      await container.init(
        storage: storage,
        networkStream: net.stream,
        mutationHandlers: {
          'sync': (_) async => replayed = true,
        },
        registerDevTools: true,
      );

      container.mutationQueue.add(ZenMutationJob(
        id: 'j1',
        mutationKey: 'sync',
        action: ZenMutationAction.update,
        payload: {'k': 1},
        createdAt: DateTime.now(),
      ));
      await container.mutationQueue.process();
      expect(replayed, true);

      // Broadcast stream path too
      final broadcastNet = StreamController<bool>.broadcast();
      container.setNetworkStream(broadcastNet.stream);
      broadcastNet.add(true);
      await Future<void>.delayed(Duration.zero);

      container.dispose();
      // Idempotent second dispose
      container.dispose();
      expect(container.isDisposed, true);
      expect(container.allScopes, isEmpty);

      // Operations after dispose throw StateError
      expect(() => container.rootScope, throwsStateError);
      expect(() => container.createScope(), throwsStateError);
      expect(() => container.init(), throwsStateError);
      expect(() => container.registerModules([]), throwsStateError);
      expect(
        () => container.setNetworkStream(broadcastNet.stream),
        throwsStateError,
      );

      await net.close();
      await broadcastNet.close();
    });

    test('ZenContainer.global.dispose() resets instead of disposing globally',
        () {
      expect(Zen.container, same(ZenContainer.global));
      Zen.put<String>('hello', tag: 'g');
      expect(Zen.find<String>(tag: 'g'), 'hello');
      expect(ZenScope.activeScopes, isNotEmpty);
      ZenScope.clearActiveScopes();
      expect(ZenScope.activeScopes, isEmpty);
      ZenQueryConsumer.resetTracking();

      ZenContainer.global.dispose();

      expect(ZenContainer.global.isDisposed, false);
      expect(Zen.findOrNull<String>(tag: 'g'), isNull);
      // Still usable afterwards
      Zen.put<String>('world', tag: 'g');
      expect(Zen.find<String>(tag: 'g'), 'world');
    });

    test('activeContainers skips untouched global when custom containers exist',
        () {
      // No custom containers -> returns global
      expect(ZenContainer.activeContainers, [ZenContainer.global]);

      final c1 = ZenContainer(name: 'Custom1');
      final c2 = ZenContainer(name: 'Custom2');

      // Global has no activity -> only custom containers returned
      expect(ZenContainer.activeContainers, containsAll([c1, c2]));
      expect(
          ZenContainer.activeContainers, isNot(contains(ZenContainer.global)));

      // Give global activity -> global is included
      Zen.put<String>('global-active');
      expect(
        ZenContainer.activeContainers,
        containsAll([ZenContainer.global, c1, c2]),
      );

      // Dispose c1 -> pruned from activeContainers
      c1.dispose();
      expect(ZenContainer.activeContainers, isNot(contains(c1)));
      expect(ZenContainer.activeContainers, contains(c2));

      c2.dispose();
    });

    test('reset() disposes standalone scopes owned by container', () {
      final container = ZenContainer(name: 'ResetTest');
      final standalone = ZenScope(name: 'Standalone', container: container);
      standalone.put(_TestService('s'));

      expect(container.activeScopes, contains(standalone));
      expect(container.allScopes, contains(standalone));

      container.reset();
      expect(standalone.isDisposed, true);
      expect(container.activeScopes, isEmpty);

      // clearActiveScopes utility
      final s2 = container.createScope(name: 'S2');
      expect(container.activeScopes, contains(s2));
      container.clearActiveScopes();
      expect(container.activeScopes, isEmpty);
      s2.dispose();
      container.dispose();
    });
  });

  group('Multi-container isolation', () {
    test('DI, scopes, and modules are completely isolated between containers',
        () async {
      final c1 = ZenContainer(name: 'C1');
      final c2 = ZenContainer(name: 'C2');

      final svc1 = c1.put(_TestService('one'));
      final svc2 = c2.put(_TestService('two'));
      c1.putLazy<int>(() => 101);
      c2.putLazy<int>(() => 202);

      expect(c1.find<_TestService>(), same(svc1));
      expect(c2.find<_TestService>(), same(svc2));
      expect(c1.find<int>(), 101);
      expect(c2.find<int>(), 202);
      expect(c1.exists<int>(), true);
      expect(c1.findOrNull<double>(), isNull);

      expect(c1.delete<int>(), true);
      expect(c1.exists<int>(), false);
      expect(c2.exists<int>(), true);

      c1.deleteAll(force: true);
      expect(c1.exists<_TestService>(), false);
      expect(c2.exists<_TestService>(), true);

      // Modules isolation
      final log = <String>[];
      final core = _CoreModule(log);
      final feat = _FeatureModule(log, core);

      // Empty list is a no-op
      await c1.registerModules([]);
      await c1.registerModules([feat]);
      // Re-registering already loaded module skips it
      await c1.registerModules([core]);

      expect(log, [
        'register:Core',
        'init:Core',
        'register:Feature',
        'init:Feature',
      ]);
      expect(c1.hasModule('CoreModule'), true);
      expect(c1.getModule('FeatureModule'), same(feat));
      expect(c1.getAllModules().keys,
          containsAll(['CoreModule', 'FeatureModule']));
      expect(c2.hasModule('CoreModule'), false);
      expect(c1.find<String>(tag: 'feature'), 'feature-uses-core-value');
      expect(c2.findOrNull<String>(tag: 'feature'), isNull);

      c1.clearModules();
      expect(c1.hasModule('CoreModule'), false);

      c1.dispose();
      c2.dispose();
    });

    test('Query cache, infinite queries, stream queries, and filters isolate',
        () async {
      final c1 = ZenContainer(name: 'QC1');
      final c2 = ZenContainer(name: 'QC2');
      c1.queryCache.configureForTesting(useRealTimers: false);
      c2.queryCache.configureForTesting(useRealTimers: false);

      // Per-container ZenQueryClient defaults
      c1.put(const ZenQueryClient(
        defaultOptions: ZenQueryClientOptions(
          queries: ZenQueryConfig(staleTime: Duration(minutes: 10)),
        ),
      ));
      c2.put(const ZenQueryClient(
        defaultOptions: ZenQueryClientOptions(
          queries: ZenQueryConfig(staleTime: Duration(seconds: 5)),
        ),
      ));

      var c1Fetches = 0;
      var c2Fetches = 0;
      final q1 = ZenQuery<String>(
        queryKey: 'users:1',
        container: c1,
        tags: ['users'],
        fetcher: (_) async => 'c1-v${++c1Fetches}',
        config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
      );
      final q2 = ZenQuery<String>(
        queryKey: 'users:1',
        container: c2,
        tags: ['users'],
        fetcher: (_) async => 'c2-v${++c2Fetches}',
        config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
      );

      expect(q1.config.staleTime, const Duration(minutes: 10));
      expect(q2.config.staleTime, const Duration(seconds: 5));

      await q1.fetch();
      await q2.fetch();
      expect(q1.data.value, 'c1-v1');
      expect(q2.data.value, 'c2-v1');

      // setQueriesData on c1 does NOT mutate c2
      c1.setQueriesData<String>(
        const ZenQueryFilter(tags: ['users']),
        (old) => '$old-updated',
      );
      expect(q1.data.value, 'c1-v1-updated');
      expect(q2.data.value, 'c2-v1');

      // invalidateQueries & refetchQueries on c1 does NOT affect c2
      c1.invalidateQueries(const ZenQueryFilter(tags: ['users']));
      await c1.refetchQueries(const ZenQueryFilter(tags: ['users']));
      expect(c1Fetches, greaterThanOrEqualTo(2));
      expect(c2Fetches, 1);

      // cancelQueries & resetQueries & removeQueries & clearQueryCache
      c1.cancelQueries(const ZenQueryFilter(tags: ['users']));
      c1.resetQueries(const ZenQueryFilter(tags: ['users']));
      expect(q1.status.value, ZenQueryStatus.idle);
      expect(q2.status.value, ZenQueryStatus.success);

      c1.removeQueries(const ZenQueryFilter(tags: ['users']));
      expect(c1.queryCache.getQuery<String>('users:1'), isNull);
      expect(c2.queryCache.getQuery<String>('users:1'), same(q2));

      c1.clearQueryCache();
      expect(c2.queryCache.getQuery<String>('users:1'), same(q2));

      // InfiniteQuery & StreamQuery container isolation
      final inf1 = ZenInfiniteQuery<String>(
        queryKey: 'feed',
        container: c1,
        infiniteFetcher: (page, _) async => 'c1-page-$page',
        getNextPageParam: (_, __) => null,
        initialPageParam: 1,
        config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
      );
      await inf1.fetch();
      expect(c1.queryCache.getCachedData<List<String>>('feed'), ['c1-page-1']);
      expect(c2.queryCache.getCachedData<List<String>>('feed'), isNull);

      final sc = StreamController<int>.broadcast();
      final sq1 = ZenStreamQuery<int>(
        queryKey: 'ticker',
        container: c1,
        streamFn: () => sc.stream,
      );
      sc.add(7);
      await Future<void>.delayed(Duration.zero);
      expect(c1.queryCache.getCachedData<int>('ticker'), 7);
      expect(c2.queryCache.getCachedData<int>('ticker'), isNull);

      await sc.close();
      sq1.dispose();
      inf1.dispose();
      q1.dispose();
      q2.dispose();
      c1.dispose();
      c2.dispose();
    });

    test('activeFetches, activeMutations, and optimistic helpers isolate',
        () async {
      final c1 = ZenContainer(name: 'Mut1');
      final c2 = ZenContainer(name: 'Mut2');
      c1.queryCache.configureForTesting(useRealTimers: false);
      c2.queryCache.configureForTesting(useRealTimers: false);

      // Active fetches tracking
      final fetchGate = Completer<String>();
      final q = ZenQuery<String>(
        queryKey: 'slow',
        container: c1,
        fetcher: (_) => fetchGate.future,
        config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
      );
      final fetchFut = q.fetch();
      expect(c1.isFetching, true);
      expect(c2.isFetching, false);
      fetchGate.complete('done');
      await fetchFut;
      expect(c1.isFetching, false);

      // Active mutations & per-key counters
      final mutGate = Completer<String>();
      final m = ZenMutation<String, String>(
        mutationKey: 'save',
        container: c1,
        mutationFn: (_) => mutGate.future,
      );
      final mutFut = m.mutate('x');
      expect(c1.isMutating, true);
      expect(c1.isMutatingKey('save'), true);
      expect(c1.activeMutationsForKey('save'), 1);
      expect(c2.isMutating, false);
      expect(c2.isMutatingKey('save'), false);
      expect(c2.activeMutationsForKey('save'), 0);
      mutGate.complete('saved');
      await mutFut;
      expect(c1.isMutating, false);
      expect(c1.isMutatingKey('save'), false);

      // All 6 ZenMutation static optimistic helpers with explicit container:
      c1.queryCache.setQueryData<List<String>>('todos', (_) => ['a']);
      c2.queryCache.setQueryData<List<String>>('todos', (_) => ['other']);

      final listPut = ZenMutation.listPut<String>(
        queryKey: 'todos',
        container: c1,
        mutationFn: (item) async => item,
      );
      await listPut.mutate('b');
      expect(c1.queryCache.getCachedData<List<String>>('todos'), ['b', 'a']);
      expect(c2.queryCache.getCachedData<List<String>>('todos'), ['other']);

      final listSet = ZenMutation.listSet<String>(
        queryKey: 'todos',
        container: c1,
        where: (existing, next) => existing == 'b',
        mutationFn: (item) async => item,
      );
      await listSet.mutate('b-edited');
      expect(
        c1.queryCache.getCachedData<List<String>>('todos'),
        ['b-edited', 'a'],
      );

      final listRemove = ZenMutation.listRemove<String>(
        queryKey: 'todos',
        container: c1,
        where: (existing, target) => existing == target,
        mutationFn: (_) async {},
      );
      await listRemove.mutate('a');
      expect(c1.queryCache.getCachedData<List<String>>('todos'), ['b-edited']);

      // Single-value put / set / remove helpers
      final singlePut = ZenMutation.put<String>(
        queryKey: 'item',
        container: c1,
        mutationFn: (v) async => v,
      );
      await singlePut.mutate('first');
      expect(c1.queryCache.getCachedData<String>('item'), 'first');
      expect(c2.queryCache.getCachedData<String>('item'), isNull);

      final singleSet = ZenMutation.set<String>(
        queryKey: 'item',
        container: c1,
        mutationFn: (v) async => v,
      );
      await singleSet.mutate('second');
      expect(c1.queryCache.getCachedData<String>('item'), 'second');

      final singleRemove = ZenMutation.remove(
        queryKey: 'item',
        container: c1,
        mutationFn: () async {},
      );
      await singleRemove.mutate(null);
      expect(c1.queryCache.getCachedData<String>('item'), isNull);

      // Rollback on failure in container-scoped listPut
      final failingPut = ZenMutation.listPut<String>(
        queryKey: 'todos',
        container: c1,
        mutationFn: (_) async => throw Exception('server error'),
      );
      await failingPut.mutate('bad');
      expect(c1.queryCache.getCachedData<List<String>>('todos'), ['b-edited']);

      listPut.dispose();
      listSet.dispose();
      listRemove.dispose();
      singlePut.dispose();
      singleSet.dispose();
      singleRemove.dispose();
      failingPut.dispose();
      m.dispose();
      q.dispose();
      c1.dispose();
      c2.dispose();
    });

    test('ZenLifecycleManager and ZenTestMode isolate per container', () async {
      final c1 = ZenContainer(name: 'Life1');
      final c2 = ZenContainer(name: 'Life2');

      // Only initialize c1's lifecycle observer; c2 stays unobserved
      await c1.init(registerDevTools: false);

      final ctrl1 = c1.put(_LifecycleCtrl());
      final ctrl2 = c2.put(_LifecycleCtrl());

      final binding = TestWidgetsFlutterBinding.instance;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.detached);

      expect(ctrl1.pauseCount, 1);
      expect(ctrl1.resumeCount, 1);
      expect(ctrl1.hiddenCount, 1);
      expect(ctrl1.inactiveCount, 1);
      expect(ctrl1.detachedCount, 1);

      expect(ctrl2.pauseCount, 0);
      expect(ctrl2.resumeCount, 0);

      // ZenTestMode.forContainer via container.testMode()
      final tm = c1.testMode();
      tm.mock<String>('mock-c1');
      expect(c1.find<String>(), 'mock-c1');
      expect(c2.findOrNull<String>(), isNull);

      c1.dispose();
      c2.dispose();
    });

    test('ZenDebug supports explicit container parameter', () {
      final c1 = ZenContainer(name: 'Dbg1');
      final c2 = ZenContainer(name: 'Dbg2');

      final s1 = c1.put(_TestService('dbg1'));
      c2.put(_TestService('dbg2'));
      final child = c1.createScope(name: 'Child1');
      child.put(_LifecycleCtrl());

      expect(ZenDebug.allScopesFor(c1).length, 2);
      expect(
        ZenDebug.findAllInstancesOfType<_TestService>(container: c1).length,
        1,
      );
      expect(
        ZenDebug.findScopeContaining(s1, container: c1),
        same(c1.rootScope),
      );

      final stats1 = ZenDebug.getSystemStats(container: c1);
      expect(stats1['totalScopes'], 2);

      expect(ZenDebug.getHierarchyInfo(container: c1),
          isA<Map<String, dynamic>>());
      expect(ZenDebug.dumpScopes(container: c1), contains('Child1'));
      expect(ZenDebug.dumpModules(container: c1), isA<String>());
      expect(ZenDebug.generateSystemReport(container: c1), contains('Child1'));

      c1.dispose();
      c2.dispose();
    });

    test(
        'ZenScope._initializeController restores currentParentController when onInit throws',
        () {
      final container = ZenContainer(name: 'CrashSafe');
      final parentCtrl = _ChildTrackingCtrl();
      ZenController.currentParentController = parentCtrl;

      expect(
        () => container.put(_ThrowingInitCtrl()),
        throwsStateError,
      );
      // Parent controller must be cleanly restored even though child onInit threw
      expect(ZenController.currentParentController, same(parentCtrl));
      ZenController.currentParentController = null;

      container.dispose();
    });

    test(
        'mid-flight container.reset() never underflows activeFetches or activeMutations below zero',
        () async {
      final container = ZenContainer(name: 'ResetUnderflow')
        ..queryCache.configureForTesting(useRealTimers: false);

      final qGate = Completer<String>();
      final pGate = Completer<String>();
      final mGate = Completer<String>();

      final q = ZenQuery<String>(
        queryKey: 'u:q',
        container: container,
        fetcher: (_) => qGate.future,
        config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
      );
      final m = ZenMutation<String, String>(
        mutationKey: 'u:m',
        container: container,
        mutationFn: (_) => mGate.future,
      );

      final qFut = q.fetch().catchError((_) => '');
      final pFut = container.queryCache.prefetch<String>(
        queryKey: 'u:p',
        fetcher: () => pGate.future,
      );
      final mFut = m.mutate('go');

      expect(container.activeFetches.value, 2);
      expect(container.activeMutations.value, 1);

      // Reset counters to 0 while fetches & mutation are in-flight
      container.reset();
      expect(container.activeFetches.value, 0);
      expect(container.activeMutations.value, 0);

      // Completing them afterwards must clamp at 0 (never -1)
      qGate.complete('ok');
      pGate.complete('ok');
      mGate.complete('ok');
      await Future.wait<void>([qFut, pFut, mFut]);

      expect(container.activeFetches.value, 0);
      expect(container.activeMutations.value, 0);

      if (!q.isDisposed) q.dispose();
      if (!m.isDisposed) m.dispose();
      container.dispose();
    });

    test(
        'ZenController optimistic mutation factories bind to owning container even in late final fields',
        () async {
      final c1 = ZenContainer(name: 'CtrlMut1')
        ..queryCache.configureForTesting(useRealTimers: false);
      c1.queryCache.setQueryData<List<String>>('items', (_) => ['a']);
      Zen.queryCache.setQueryData<List<String>>('items', (_) => ['global']);

      final ctrl = c1.put(_OptimisticMutationCtrl());
      // Simulate lazy evaluation during build() when currentParentController == null
      expect(ZenController.currentParentController, isNull);

      await ctrl.addItem.mutate('b');
      expect(c1.queryCache.getCachedData<List<String>>('items'), ['b', 'a']);
      expect(Zen.queryCache.getCachedData<List<String>>('items'), ['global']);

      await ctrl.editItem.mutate('b2');
      expect(c1.queryCache.getCachedData<List<String>>('items'), ['b2', 'a']);

      await ctrl.deleteItem.mutate('a');
      expect(c1.queryCache.getCachedData<List<String>>('items'), ['b2']);

      await ctrl.createSingle.mutate('v1');
      expect(c1.queryCache.getCachedData<String>('single'), 'v1');
      expect(Zen.queryCache.getCachedData<String>('single'), isNull);

      await ctrl.updateSingle.mutate('v2');
      expect(c1.queryCache.getCachedData<String>('single'), 'v2');

      await ctrl.removeSingle.mutate(null);
      expect(c1.queryCache.getCachedData<String>('single'), isNull);

      // Disposing container disposes controller and all 6 tracked mutations
      c1.dispose();
      expect(ctrl.addItem.isDisposed, true);
      expect(ctrl.editItem.isDisposed, true);
      expect(ctrl.deleteItem.isDisposed, true);
      expect(ctrl.createSingle.isDisposed, true);
      expect(ctrl.updateSingle.isDisposed, true);
      expect(ctrl.removeSingle.isDisposed, true);

      // Calling any factory on a disposed controller throws StateError
      expect(
        () => ctrl.listPutMutation<String>(
          queryKey: 'x',
          mutationFn: (v) async => v,
        ),
        throwsStateError,
      );
      expect(
        () => ctrl.listSetMutation<String>(
          queryKey: 'x',
          where: (a, b) => a == b,
          mutationFn: (v) async => v,
        ),
        throwsStateError,
      );
      expect(
        () => ctrl.listRemoveMutation<String>(
          queryKey: 'x',
          where: (a, b) => a == b,
          mutationFn: (_) async {},
        ),
        throwsStateError,
      );
      expect(
        () => ctrl.putMutation<String>(
          queryKey: 'x',
          mutationFn: (v) async => v,
        ),
        throwsStateError,
      );
      expect(
        () => ctrl.setMutation<String>(
          queryKey: 'x',
          mutationFn: (v) async => v,
        ),
        throwsStateError,
      );
      expect(
        () => ctrl.removeMutation(
          queryKey: 'x',
          mutationFn: () async {},
        ),
        throwsStateError,
      );
    });
  });
}

class _OptimisticMutationCtrl extends ZenController {
  late final addItem = listPutMutation<String>(
    queryKey: 'items',
    mutationFn: (item) async => item,
  );
  late final editItem = listSetMutation<String>(
    queryKey: 'items',
    where: (existing, _) => existing == 'b',
    mutationFn: (item) async => item,
  );
  late final deleteItem = listRemoveMutation<String>(
    queryKey: 'items',
    where: (existing, target) => existing == target,
    mutationFn: (_) async {},
  );
  late final createSingle = putMutation<String>(
    queryKey: 'single',
    mutationFn: (v) async => v,
  );
  late final updateSingle = setMutation<String>(
    queryKey: 'single',
    mutationFn: (v) async => v,
  );
  late final removeSingle = removeMutation(
    queryKey: 'single',
    mutationFn: () async {},
  );
}
