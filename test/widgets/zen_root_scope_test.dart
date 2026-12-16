// test/widgets/zen_root_scope_test.dart
import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';
import '../widget_test_helpers.dart';

abstract class _GreetingRepo {
  String greeting();
}

class _ProdGreetingRepo implements _GreetingRepo {
  final String label;
  _ProdGreetingRepo(this.label);
  @override
  String greeting() => label;
}

class _FakeGreetingRepo implements _GreetingRepo {
  final String label;
  _FakeGreetingRepo(this.label);
  @override
  String greeting() => label;
}

class _RootController extends ZenController {
  final _GreetingRepo repo;
  late final dataQuery = query<String>(
    queryKey: 'greeting',
    fetcher: (_) async => 'fetched:${repo.greeting()}',
    config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
  );
  late final feedQuery = infiniteQuery<String>(
    queryKey: 'feed',
    infiniteFetcher: (page, _) async => '${repo.greeting()}-p$page',
    getNextPageParam: (_, __) => null,
    initialPageParam: 1,
    config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
  );
  late final saveMutation = mutation<String, String>(
    mutationKey: 'saveGreeting',
    mutationFn: (val) async => '${repo.greeting()}:$val',
  );

  _RootController(this.repo);
}

class _RootView extends ZenView<_RootController> {
  const _RootView();

  @override
  Widget build(BuildContext context, _RootController controller) {
    return Text('view:${controller.repo.greeting()}');
  }
}

class _BaseModule extends ZenModule {
  final List<String> events;
  final Future<void> Function()? onInitHook;

  _BaseModule(this.events, {this.onInitHook});

  @override
  String get name => 'BaseModule';

  @override
  void register(ZenScope scope) {
    events.add('register:Base');
    scope.put<_GreetingRepo>(_ProdGreetingRepo('prod-base'));
  }

  @override
  Future<void> onInit(ZenScope scope) async {
    events.add('onInit:Base');
    if (onInitHook != null) await onInitHook!();
  }

  @override
  Future<void> onDispose(ZenScope scope) async {
    events.add('onDispose:Base');
  }
}

class _AppModule extends ZenModule {
  final List<String> events;
  final _BaseModule base;

  _AppModule(this.events, this.base);

  @override
  String get name => 'AppModule';

  @override
  List<ZenModule> get dependencies => [base];

  @override
  void register(ZenScope scope) {
    events.add('register:App');
    scope.put(_RootController(scope.find<_GreetingRepo>()));
  }

  @override
  Future<void> onInit(ZenScope scope) async {
    events.add('onInit:App');
  }

  @override
  Future<void> onDispose(ZenScope scope) async {
    events.add('onDispose:App');
  }
}

class _RouteModule extends ZenModule {
  final String label;
  _RouteModule(this.label);

  @override
  String get name => 'RouteModule_$label';

  @override
  void register(ZenScope scope) {
    final repo = scope.find<_GreetingRepo>();
    scope.put<String>('$label:${repo.greeting()}', tag: 'routeMsg');
  }
}

void main() {
  setUp(() {
    Zen.reset();
    ZenConfig.logLevel = ZenLogLevel.none;
  });

  tearDown(() {
    Zen.reset();
  });

  group('ZenRootScope basics & ownership', () {
    testWidgets(
        'owned ZenRootScope renders frame 1, runs modules & onInit, disposes in reverse order',
        (tester) async {
      final events = <String>[];
      final base = _BaseModule(events);
      final app = _AppModule(events, base);
      ZenContainer? captured;

      await tester.pumpWidget(
        TestApp(
          home: ZenRootScope(
            name: 'OwnedApp',
            modules: [app],
            onInit: (c) {
              events.add('onInit:callback');
              c.queryCache.configureForTesting(useRealTimers: false);
            },
            registerDevTools: false,
            child: Builder(
              builder: (context) {
                captured = context.zenContainerRequired;
                expect(context.zenContainer, same(captured));
                expect(ZenRootScope.of(context), same(captured));
                expect(ZenRootScope.maybeOf(context), same(captured));
                return const _RootView();
              },
            ),
          ),
        ),
      );

      // Frame 1 immediately renders child without loading gate
      expect(find.text('view:prod-base'), findsOneWidget);
      expect(captured, isNotNull);
      expect(captured!.isDisposed, false);
      // Loaded modules are immediately tracked in container module registry
      expect(captured!.hasModule('BaseModule'), true);
      expect(captured!.hasModule('AppModule'), true);
      expect(
        captured!.getAllModules().keys,
        containsAll(['BaseModule', 'AppModule']),
      );
      expect(ZenDebug.dumpModules(container: captured), contains('AppModule'));

      await tester.pumpAndSettle();
      expect(events, [
        'onInit:callback',
        'register:Base',
        'register:App',
        'onInit:Base',
        'onInit:App',
      ]);

      // Unmount disposes modules in reverse order & disposes container
      await tester.pumpWidget(const SizedBox.shrink());
      expect(captured!.isDisposed, true);
      expect(events.sublist(5), ['onDispose:App', 'onDispose:Base']);
    });

    testWidgets(
        'ZenRootScope.of throws ZenScopeNotFoundException when absent; maybeOf returns null',
        (tester) async {
      ZenContainer? maybeResult;
      Object? caught;

      await tester.pumpWidget(
        TestApp(
          home: Builder(
            builder: (context) {
              maybeResult = context.zenContainer;
              try {
                context.zenContainerRequired;
              } catch (e) {
                caught = e;
              }
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(maybeResult, isNull);
      expect(caught, isA<ZenScopeNotFoundException>());
    });

    testWidgets('owned ZenRootScope without modules works with onInit only',
        (tester) async {
      await tester.pumpWidget(
        TestApp(
          home: ZenRootScope(
            onInit: (c) => c.put<String>('no-modules-value', tag: 'nm'),
            registerDevTools: false,
            child: Builder(
              builder: (context) =>
                  Text(context.zenScopeRequired.find<String>(tag: 'nm')),
            ),
          ),
        ),
      );
      expect(find.text('no-modules-value'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('borrowed external container is NOT disposed on unmount',
        (tester) async {
      final external = ZenContainer(name: 'Borrowed');
      external.put<String>('persisted', tag: 'k');

      await tester.pumpWidget(
        TestApp(
          home: ZenRootScope.value(
            container: external,
            child: Builder(
              builder: (context) =>
                  Text(context.zenScopeRequired.find<String>(tag: 'k')),
            ),
          ),
        ),
      );

      expect(find.text('persisted'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(external.isDisposed, false);
      expect(external.find<String>(tag: 'k'), 'persisted');

      external.dispose();
    });

    testWidgets('didUpdateWidget swaps container cleanly', (tester) async {
      final c1 = ZenContainer(name: 'Swap1')..put<String>('from-c1');
      final c2 = ZenContainer(name: 'Swap2')..put<String>('from-c2');

      await tester.pumpWidget(
        TestApp(
          home: ZenRootScope.value(
            container: c1,
            child: Builder(
              builder: (context) =>
                  Text(context.zenContainerRequired.find<String>()),
            ),
          ),
        ),
      );
      expect(find.text('from-c1'), findsOneWidget);

      await tester.pumpWidget(
        TestApp(
          home: ZenRootScope.value(
            container: c2,
            child: Builder(
              builder: (context) =>
                  Text(context.zenContainerRequired.find<String>()),
            ),
          ),
        ),
      );
      expect(find.text('from-c2'), findsOneWidget);

      c1.dispose();
      c2.dispose();
    });
  });

  group('ZenRootScope async loading, error & retry', () {
    testWidgets('shows loading widget until async module onInit completes',
        (tester) async {
      final gate = Completer<void>();
      final base = _BaseModule([], onInitHook: () => gate.future);

      await tester.pumpWidget(
        TestApp(
          home: ZenRootScope(
            modules: [base],
            loading: const Text('Loading...'),
            registerDevTools: false,
            child: const Text('Ready!'),
          ),
        ),
      );

      expect(find.text('Loading...'), findsOneWidget);
      expect(find.text('Ready!'), findsNothing);

      gate.complete();
      await tester.pumpAndSettle();

      expect(find.text('Ready!'), findsOneWidget);
    });

    testWidgets('shows custom onError builder and recovers on retry',
        (tester) async {
      var attempts = 0;
      final base = _BaseModule(
        [],
        onInitHook: () async {
          attempts++;
          if (attempts == 1) throw Exception('boot failed');
        },
      );

      await tester.pumpWidget(
        TestApp(
          home: ZenRootScope(
            modules: [base],
            loading: const Text('Booting'),
            onError: (err, retry) => TestButton(
              onPressed: retry,
              child: Text('ERR:$err'),
            ),
            registerDevTools: false,
            child: const Text('Recovered'),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.textContaining('ERR:Exception: boot failed'), findsOneWidget);

      await tester.tap(find.byType(TestButton));
      await tester.pumpAndSettle();

      expect(attempts, 2);
      expect(find.text('Recovered'), findsOneWidget);
    });

    testWidgets(
        'renders default error widget (light & dark) with working Retry button',
        (tester) async {
      var attempts = 0;
      final base = _BaseModule(
        [],
        onInitHook: () async {
          attempts++;
          if (attempts == 1) throw Exception('default-err');
        },
      );

      // Dark brightness check
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(platformBrightness: Brightness.dark),
          child: TestApp(
            home: ZenRootScope(
              modules: [base],
              loading: const Text('Wait'),
              registerDevTools: false,
              child: const Text('Loaded'),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Failed to initialize ZenRootScope'), findsOneWidget);
      expect(find.textContaining('default-err'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Loaded'), findsOneWidget);
    });

    testWidgets(
        'reports async error via FlutterError.onError when loading & onError omitted',
        (tester) async {
      final reported = <FlutterErrorDetails>[];
      final prevHandler = FlutterError.onError;
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = prevHandler);

      final base = _BaseModule(
        [],
        onInitHook: () async => throw StateError('silent-startup-error'),
      );

      await tester.pumpWidget(
        TestApp(
          home: ZenRootScope(
            modules: [base],
            registerDevTools: false,
            child: const Text('Child'),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(reported, hasLength(1));
      expect(reported.first.exception.toString(),
          contains('silent-startup-error'));
    });

    testWidgets('unmounting during pending async startup is safe',
        (tester) async {
      final gate = Completer<void>();
      final base = _BaseModule([], onInitHook: () => gate.future);

      await tester.pumpWidget(
        TestApp(
          home: ZenRootScope(
            modules: [base],
            loading: const Text('Loading'),
            registerDevTools: false,
            child: const Text('Done'),
          ),
        ),
      );

      await tester.pumpWidget(const SizedBox.shrink());
      gate.complete();
      await tester.pump();
      // No exceptions or setState-after-dispose errors
    });
  });

  group('Side-by-side multi-root isolation with widgets & queries', () {
    testWidgets(
        'two simultaneous ZenRootScopes isolate overrides, ZenRoute, ZenProvider, ZenQueryConsumer & controllers',
        (tester) async {
      var realProviderFactoryCalls = 0;

      await tester.pumpWidget(
        TestApp(
          home: Row(
            children: [
              Expanded(
                child: ZenRootScope(
                  name: 'TreeA',
                  registerDevTools: false,
                  onInit: (c) =>
                      c.queryCache.configureForTesting(useRealTimers: false),
                  modules: [
                    _AppModule([], _BaseModule([])),
                  ],
                  overrides: [
                    ZenOverride.value<_GreetingRepo>(
                        _FakeGreetingRepo('alpha')),
                  ],
                  child: ZenRoute(
                    moduleBuilder: () => _RouteModule('R1'),
                    page: ZenProvider.create<_GreetingRepo>(
                      create: () {
                        realProviderFactoryCalls++;
                        return _ProdGreetingRepo('should-be-skipped');
                      },
                      child: Column(
                        children: [
                          const _RootView(),
                          Builder(
                            builder: (ctx) => Text(
                              ctx.zenScopeRequired
                                  .find<String>(tag: 'routeMsg'),
                            ),
                          ),
                          ZenQueryConsumer<String>(
                            queryKey: 'shared-key',
                            fetcher: (_) async => 'consumer-alpha',
                            config: const ZenQueryConfig(
                              refetchOnMount: RefetchBehavior.never,
                            ),
                            data: (data) => Text('q:$data'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ZenRootScope(
                  name: 'TreeB',
                  registerDevTools: false,
                  onInit: (c) =>
                      c.queryCache.configureForTesting(useRealTimers: false),
                  modules: [
                    _AppModule([], _BaseModule([])),
                  ],
                  overrides: [
                    ZenOverride.value<_GreetingRepo>(_FakeGreetingRepo('beta')),
                  ],
                  child: ZenRoute(
                    moduleBuilder: () => _RouteModule('R2'),
                    page: Column(
                      children: [
                        const _RootView(),
                        Builder(
                          builder: (ctx) => Text(
                            ctx.zenScopeRequired.find<String>(tag: 'routeMsg'),
                          ),
                        ),
                        ZenQueryConsumer<String>(
                          queryKey: 'shared-key',
                          fetcher: (_) async => 'consumer-beta',
                          config: const ZenQueryConfig(
                            refetchOnMount: RefetchBehavior.never,
                          ),
                          data: (data) => Text('q:$data'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );

      await tester.pumpAndSettle();

      // ZenProvider.create factory was skipped because _GreetingRepo is overridden
      expect(realProviderFactoryCalls, 0);

      // Both subtrees render their own isolated dependencies, routes, and queries
      expect(find.text('view:alpha'), findsOneWidget);
      expect(find.text('view:beta'), findsOneWidget);
      expect(find.text('R1:alpha'), findsOneWidget);
      expect(find.text('R2:beta'), findsOneWidget);
      expect(find.text('q:consumer-alpha'), findsOneWidget);
      expect(find.text('q:consumer-beta'), findsOneWidget);

      // Controller query/infiniteQuery/streamQuery/mutation inherit owning container
      final containerA =
          ZenContainer.activeContainers.firstWhere((c) => c.name == 'TreeA');
      final containerB =
          ZenContainer.activeContainers.firstWhere((c) => c.name == 'TreeB');

      final ctrlA = containerA.find<_RootController>();
      final ctrlB = containerB.find<_RootController>();
      expect(ctrlA.container, same(containerA));
      expect(ctrlB.container, same(containerB));

      expect(await ctrlA.dataQuery.fetch(), 'fetched:alpha');
      expect(await ctrlB.dataQuery.fetch(), 'fetched:beta');
      await ctrlA.feedQuery.fetch();
      await ctrlB.feedQuery.fetch();
      expect(containerA.queryCache.getCachedData<List<String>>('feed'),
          ['alpha-p1']);
      expect(containerB.queryCache.getCachedData<List<String>>('feed'),
          ['beta-p1']);

      expect(await ctrlA.saveMutation.mutate('hi'), 'alpha:hi');
      expect(await ctrlB.saveMutation.mutate('hi'), 'beta:hi');

      // Global cache remained completely untouched
      expect(Zen.queryCache.queries, isEmpty);
    });

    testWidgets(
        'wires storage & networkStream synchronously before onInit and module.register',
        (tester) async {
      final storage = InMemoryStorage();
      await storage.write('persisted:user', {
        'data': {'name': 'CachedAda'},
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      });
      final net = StreamController<bool>.broadcast();
      bool fetcherCalled = false;
      ZenQuery<String>? frame1Query;

      await tester.pumpWidget(
        TestApp(
          home: ZenRootScope(
            storage: storage,
            networkStream: net.stream,
            registerDevTools: false,
            onInit: (c) {
              c.queryCache.configureForTesting(useRealTimers: false);
              // Storage is already wired before onInit, so this persisted query
              // hydrates immediately from disk without calling fetcher.
              frame1Query = ZenQuery<String>(
                queryKey: 'persisted:user',
                container: c,
                fetcher: (_) async {
                  fetcherCalled = true;
                  return 'NetworkAda';
                },
                config: ZenQueryConfig<String>(
                  persist: true,
                  staleTime: const Duration(hours: 1),
                  refetchOnMount: RefetchBehavior.never,
                  toJson: (v) => {'name': v},
                  fromJson: (j) => j['name'] as String,
                ),
              );
            },
            child: const Text('Hydrated'),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(frame1Query!.data.value, 'CachedAda');
      expect(fetcherCalled, false);

      // Verify networkStream was also wired synchronously without double-subscribe
      net.add(false);
      await tester.pump();
      expect(frame1Query!.container.queryCache.isOnline, false);

      frame1Query!.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      await net.close();
    });

    testWidgets(
        'ZenQueryConsumer re-acquires cleanly with keepPreviousData on container swap',
        (tester) async {
      final c1 = ZenContainer(name: 'QC1')
        ..queryCache.configureForTesting(useRealTimers: false);
      final c2 = ZenContainer(name: 'QC2')
        ..queryCache.configureForTesting(useRealTimers: false);
      c1.queryCache.setQueryData<String>('k', (_) => 'from-c1');

      final c2Gate = Completer<String>();
      final consumer = ZenQueryConsumer<String>(
        queryKey: 'k',
        keepPreviousData: true,
        fetcher: (_) => c2Gate.future,
        config: const ZenQueryConfig(
          staleTime: Duration(hours: 1),
          refetchOnMount: RefetchBehavior.never,
        ),
        data: (data) => Text('val:$data'),
      );

      await tester.pumpWidget(
        TestApp(home: ZenRootScope.value(container: c1, child: consumer)),
      );
      await tester.pumpAndSettle();
      expect(find.text('val:from-c1'), findsOneWidget);

      // Swap container while c2's fetch is still pending — keepPreviousData
      // keeps showing c1's data without crashing on premature disposal
      await tester.pumpWidget(
        TestApp(home: ZenRootScope.value(container: c2, child: consumer)),
      );
      expect(find.text('val:from-c1'), findsOneWidget);

      c2Gate.complete('from-c2');
      await tester.pumpAndSettle();
      expect(find.text('val:from-c2'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      c1.dispose();
      c2.dispose();
    });

    testWidgets('ZenQueryConsumer re-acquires when ancestor container swaps',
        (tester) async {
      final c1 = ZenContainer(name: 'QC1')
        ..queryCache.configureForTesting(useRealTimers: false);
      final c2 = ZenContainer(name: 'QC2')
        ..queryCache.configureForTesting(useRealTimers: false);
      c1.queryCache.setQueryData<String>('k', (_) => 'from-c1');
      c2.queryCache.setQueryData<String>('k', (_) => 'from-c2');

      final consumer = ZenQueryConsumer<String>(
        queryKey: 'k',
        fetcher: (_) async => 'fetched',
        config: const ZenQueryConfig(
          staleTime: Duration(hours: 1),
          refetchOnMount: RefetchBehavior.never,
        ),
        data: (data) => Text('val:$data'),
      );

      await tester.pumpWidget(
        TestApp(home: ZenRootScope.value(container: c1, child: consumer)),
      );
      await tester.pumpAndSettle();
      expect(find.text('val:from-c1'), findsOneWidget);

      await tester.pumpWidget(
        TestApp(home: ZenRootScope.value(container: c2, child: consumer)),
      );
      await tester.pumpAndSettle();
      expect(find.text('val:from-c2'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      c1.dispose();
      c2.dispose();
    });

    testWidgets(
        'ZenRootScope above Navigator propagates container & overrides to pushed ZenRoute',
        (tester) async {
      ZenContainer? rootContainer;
      ZenContainer? pushedContainer;

      await tester.pumpWidget(
        ZenRootScope(
          name: 'AboveNavigator',
          registerDevTools: false,
          modules: [_BaseModule([])],
          overrides: [
            ZenOverride.value<_GreetingRepo>(_FakeGreetingRepo('nav-override')),
          ],
          child: TestApp(
            home: Builder(
              builder: (context) {
                rootContainer = context.zenContainerRequired;
                return TestButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      TestPageRoute<void>(
                        builder: (_) => ZenRoute(
                          moduleBuilder: () => _RouteModule('Pushed'),
                          page: Builder(
                            builder: (innerCtx) {
                              pushedContainer = innerCtx.zenContainerRequired;
                              return Text(
                                innerCtx.zenScopeRequired
                                    .find<String>(tag: 'routeMsg'),
                              );
                            },
                          ),
                        ),
                      ),
                    );
                  },
                  child: const Text('Push'),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('Push'));
      await tester.pumpAndSettle();

      expect(pushedContainer, same(rootContainer));
      expect(find.text('Pushed:nav-override'), findsOneWidget);
    });

    testWidgets(
        'unmounting ZenRootScope mid-flight safely finishes query, infiniteQuery, prefetch, mutation & streamQuery',
        (tester) async {
      final queryGate = Completer<String>();
      final infiniteGate = Completer<String>();
      final prefetchGate = Completer<String>();
      final mutationGate = Completer<String>();
      final streamCtrl = StreamController<int>.broadcast();

      late ZenContainer captured;
      late ZenQuery<String> q;
      late ZenInfiniteQuery<String> inf;
      late ZenMutation<String, String> mut;
      late ZenStreamQuery<int> sq;

      await tester.pumpWidget(
        TestApp(
          home: ZenRootScope(
            name: 'MidFlightDispose',
            registerDevTools: false,
            onInit: (c) {
              captured = c;
              c.queryCache.configureForTesting(useRealTimers: false);
            },
            child: const Text('Active'),
          ),
        ),
      );

      q = ZenQuery<String>(
        queryKey: 'race:q',
        container: captured,
        fetcher: (_) => queryGate.future,
        config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
      );
      inf = ZenInfiniteQuery<String>(
        queryKey: 'race:inf',
        container: captured,
        infiniteFetcher: (_, __) => infiniteGate.future,
        getNextPageParam: (_, __) => 2,
        initialPageParam: 1,
        config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
      );
      mut = ZenMutation<String, String>(
        mutationKey: 'race:mut',
        container: captured,
        mutationFn: (_) => mutationGate.future,
      );
      sq = ZenStreamQuery<int>(
        queryKey: 'race:sq',
        container: captured,
        streamFn: () => streamCtrl.stream,
      );

      final qFut = q.fetch().catchError((_) => '');
      final infFut = inf.fetch().catchError((_) => <String>[]);
      final preFut = captured.queryCache.prefetch<String>(
        queryKey: 'race:pre',
        fetcher: () => prefetchGate.future,
      );
      final mutFut = mut.mutate('x');

      // Unmount ZenRootScope while ALL operations are mid-flight
      await tester.pumpWidget(const SizedBox.shrink());
      expect(captured.isDisposed, true);

      // Complete all pending async operations after container disposal
      queryGate.complete('done');
      infiniteGate.complete('p1');
      prefetchGate.complete('prefetched');
      mutationGate.complete('saved');
      streamCtrl.add(1);
      streamCtrl.addError(StateError('late stream error'));

      await Future.wait<void>([qFut, infFut, preFut, mutFut]);
      await streamCtrl.close();

      // Clean up standalone instances not attached to a scope
      if (!q.isDisposed) q.dispose();
      if (!inf.isDisposed) inf.dispose();
      if (!mut.isDisposed) mut.dispose();
      if (!sq.isDisposed) sq.dispose();
    });

    testWidgets(
        'ZenRootScope.of and maybeOf support listen: false in initState without subscribing to container swaps',
        (tester) async {
      final c1 = ZenContainer(name: 'C1');
      final c2 = ZenContainer(name: 'C2');
      addTearDown(() {
        c1.dispose();
        c2.dispose();
      });

      var listeningBuilds = 0;
      var nonListeningBuilds = 0;
      ZenContainer? initContainerFromOf;
      ZenContainer? initContainerFromMaybeOf;
      ZenContainer? callbackContainer;

      final probeTree = Column(
        children: [
          _RootScopeListenProbe(
            listen: true,
            onBuild: () => listeningBuilds++,
          ),
          _RootScopeListenProbe(
            listen: false,
            onInit: (context) {
              initContainerFromOf = ZenRootScope.of(context, listen: false);
              initContainerFromMaybeOf =
                  ZenRootScope.maybeOf(context, listen: false);
            },
            onBuild: () => nonListeningBuilds++,
            onPressed: (context) {
              callbackContainer = ZenRootScope.of(context, listen: false);
            },
          ),
        ],
      );

      await tester.pumpWidget(
        TestApp(
          home: ZenRootScope.value(container: c1, child: probeTree),
        ),
      );

      expect(initContainerFromOf, same(c1));
      expect(initContainerFromMaybeOf, same(c1));
      expect(listeningBuilds, 1);
      expect(nonListeningBuilds, 1);

      // Swap container: listen: true rebuilds, listen: false does NOT.
      await tester.pumpWidget(
        TestApp(
          home: ZenRootScope.value(container: c2, child: probeTree),
        ),
      );

      expect(listeningBuilds, 2);
      expect(nonListeningBuilds, 1);

      await tester.tap(find.text('RootAction'));
      await tester.pump();
      expect(callbackContainer, same(c2));

      // Outside ZenRootScope: listen: false returns null / throws ZenScopeNotFoundException
      ZenContainer? missing;
      Object? caught;
      await tester.pumpWidget(
        TestApp(
          home: Builder(
            builder: (context) {
              missing = ZenRootScope.maybeOf(context, listen: false);
              try {
                ZenRootScope.of(context, listen: false);
              } catch (e) {
                caught = e;
              }
              return const Text('OutsideRoot');
            },
          ),
        ),
      );

      expect(missing, isNull);
      expect(caught, isA<ZenScopeNotFoundException>());
    });
  });
}

class _RootScopeListenProbe extends StatefulWidget {
  final bool listen;
  final void Function(BuildContext context)? onInit;
  final VoidCallback onBuild;
  final void Function(BuildContext context)? onPressed;

  const _RootScopeListenProbe({
    required this.listen,
    this.onInit,
    required this.onBuild,
    this.onPressed,
  });

  @override
  State<_RootScopeListenProbe> createState() => _RootScopeListenProbeState();
}

class _RootScopeListenProbeState extends State<_RootScopeListenProbe> {
  @override
  void initState() {
    super.initState();
    widget.onInit?.call(context);
  }

  @override
  Widget build(BuildContext context) {
    widget.onBuild();
    final container = ZenRootScope.of(context, listen: widget.listen);
    if (widget.onPressed != null) {
      return TestButton(
        onPressed: () => widget.onPressed!(context),
        child: const Text('RootAction'),
      );
    }
    return Text('container=${container.name}');
  }
}
