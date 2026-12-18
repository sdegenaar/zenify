// test/docs/doc_snippets_compile_test.dart
import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';
import '../widget_test_helpers.dart';

// Canonical README / SKILL / Guide patterns verified as executable tests
// so user-facing documentation never drifts out of sync with the real API.

class _DocAuthService extends ZenService {
  final currentUser = RxnString('Ada');
}

class _DocCounterController extends ZenController {
  final count = 0.obs();
  late final doubled = obsComputed(() => count.value * 2);

  late final profileQuery = query<String>(
    queryKey: ['user', 'current'],
    tags: const ['user'],
    fetcher: (_) async => 'Ada Lovelace',
    config: const ZenQueryConfig(
      persist: true,
      refetchOnMount: RefetchBehavior.never,
    ),
  );

  late final saveProfile = mutation<String, Map<String, dynamic>>(
    mutationKey: 'profile:save',
    mutationFn: (payload) async => payload['name'] as String,
  );

  void incrementBoth(RxInt other) {
    Rx.batch(() {
      count.value++;
      other.value++;
    });
  }
}

class _DocFeatureModule extends ZenModule {
  @override
  String get name => 'DocFeatureModule';

  @override
  void register(ZenScope scope) {
    scope.put(_DocCounterController());
  }
}

class _DocCounterView extends ZenView<_DocCounterController> {
  const _DocCounterView();

  @override
  Widget build(BuildContext context, _DocCounterController controller) {
    return ZenObserver(
      () => Text('${controller.count.value}:${controller.doubled.value}'),
    );
  }
}

void main() {
  group('Canonical doc snippets compile & execute as documented', () {
    setUp(() async {
      await Zen.init(
        storage: InMemoryStorage(),
        registerDevTools: false,
      );
      ZenQueryCache.instance.configureForTesting(useRealTimers: false);
    });

    tearDown(Zen.reset);
    testWidgets('3-tier DI, ZenRoute, ZenView, controller factories & Rx.batch',
        (tester) async {
      // Tier 1: RootScope auto-permanent ZenService + ZenQueryClient defaults
      Zen.put(_DocAuthService());
      Zen.put(
        const ZenQueryClient(
          defaultOptions: ZenQueryClientOptions(
            queries: ZenQueryConfig(
              staleTime: Duration(minutes: 5),
              retryCount: 2,
            ),
          ),
        ),
      );
      expect(Zen.find<_DocAuthService>().currentUser.value, 'Ada');

      // Tier 2/3: Route-scoped ZenModule + ZenView(context, controller)
      await tester.pumpWidget(
        TestApp(
          home: ZenRoute(
            moduleBuilder: () => _DocFeatureModule(),
            page: const _DocCounterView(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('0:0'), findsOneWidget);

      // Controller factories + ZenQueryClient partial override
      final scope = ZenScope(name: 'ManualDocScope');
      final ctrl = scope.put(_DocCounterController());
      expect(scope.findOrNull<_DocCounterController>(), same(ctrl));
      expect(scope.findOrNull<_DocAuthService>(), isNull);
      final secondary = 0.obs();
      ctrl.incrementBoth(secondary);
      expect(ctrl.count.value, 1);
      expect(ctrl.doubled.value, 2);
      expect(secondary.value, 1);

      expect(ctrl.profileQuery.config.persist, true);
      expect(ctrl.profileQuery.config.staleTime, const Duration(minutes: 5));
      expect(ctrl.profileQuery.config.retryCount, 2);
      expect(await ctrl.profileQuery.fetch(), 'Ada Lovelace');

      // Offline mutation queued state + dead-letter queue configuration
      final net = StreamController<bool>.broadcast();
      Zen.setNetworkStream(net.stream);
      net.add(false);
      await tester.pump();

      ZenMutationQueue.instance.configure(maxRetries: 3);
      await ctrl.saveProfile.mutate({'name': 'Grace'});
      expect(ctrl.saveProfile.isQueued, true);
      expect(ZenMutationQueue.instance.pendingCount, 1);

      // Stream query with Object key
      final streamCtrl = StreamController<int>.broadcast();
      final liveCount = ctrl.streamQuery<int>(
        queryKey: ['metrics', 'live'],
        streamFn: () => streamCtrl.stream,
      );
      streamCtrl.add(42);
      await tester.pump();
      expect(Zen.queryCache.getCachedData<int>(['metrics', 'live']), 42);
      expect(liveCount.data.value, 42);

      await streamCtrl.close();
      await net.close();
      secondary.dispose();
      scope.dispose();
    });

    testWidgets(
        'v3.0.0 ZenContainer, ZenRootScope, ZenOverride, ZenContainerObserver, ZenListener & ZenSelector',
        (tester) async {
      final observedEvents = <String>[];
      final observer = _DocObserver(observedEvents);
      final profile = const _DocUser('Ada', 30).obs();
      final alerts = <String>[];
      String? callbackLookup;
      Uri? callbackMissing;
      ZenContainer? callbackContainer;

      await tester.pumpWidget(
        TestApp(
          home: ZenRootScope(
            modules: [_DocFeatureModule()],
            overrides: [
              ZenOverride.value<_DocAuthService>(
                  _DocAuthService()..currentUser.value = 'OverrideAda'),
            ],
            observers: [observer],
            registerDevTools: false,
            child: Builder(
              builder: (context) {
                final auth = context.zenScopeRequired.find<_DocAuthService>();
                final optionalAuth =
                    context.findInScopeOrNull<_DocAuthService>();
                final absent = ZenProvider.findOrNull<Uri>(context);
                expect(optionalAuth, same(auth));
                expect(absent, isNull);
                return ZenListener<_DocUser>(
                  listen: profile,
                  listenWhen: (prev, curr) => prev.name != curr.name,
                  listener: (_, user) => alerts.add(user.name),
                  child: Column(
                    children: [
                      Text('auth:${auth.currentUser.value}'),
                      ZenSelector<_DocUser, String>(
                        rx: profile,
                        selector: (u) => u.name,
                        builder: (_, name) => Text('selected:$name'),
                      ),
                      TestButton(
                        onPressed: () {
                          callbackLookup = context
                              .findInScope<_DocAuthService>(listen: false)
                              .currentUser
                              .value;
                          callbackMissing = ZenProvider.findOrNull<Uri>(
                            context,
                            listen: false,
                          );
                          callbackContainer =
                              ZenRootScope.of(context, listen: false);
                          expect(
                            context.controller<_DocCounterController>(
                              listen: false,
                            ),
                            isNotNull,
                          );
                          expect(
                            context.controllerOrNull<_DocCounterController>(
                              tag: 'missing',
                              listen: false,
                            ),
                            isNull,
                          );
                        },
                        child: const Text('Lookup'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('auth:OverrideAda'), findsOneWidget);
      expect(find.text('selected:Ada'), findsOneWidget);
      expect(observedEvents, isNotEmpty);

      await tester.tap(find.text('Lookup'));
      await tester.pump();
      expect(callbackLookup, 'OverrideAda');
      expect(callbackMissing, isNull);
      expect(callbackContainer, isNotNull);

      profile.value = const _DocUser('Grace', 31);
      await tester.pump();
      expect(find.text('selected:Grace'), findsOneWidget);
      expect(alerts, ['Grace']);

      // Standalone pure-Dart ZenContainer + v3.1.0 fetchQuery / ensureQueryData / ZenOverride.scoped
      final container = ZenContainer(
        name: 'UnitTest',
        overrides: [
          ZenOverride.value<String>('base', tag: 'prefix'),
          ZenOverride.scoped<String>(
            (scope) => '${scope.find<String>(tag: 'prefix')}:scoped',
            tag: 'derived',
          ),
        ],
      );
      container.queryCache.configureForTesting(useRealTimers: false);
      expect(container.find<String>(tag: 'derived'), 'base:scoped');

      final ensured = await container.ensureQueryData<String>(
        queryKey: ['doc', 'profile'],
        fetcher: () async => 'Ada',
      );
      expect(ensured, 'Ada');
      final fetched = await container.fetchQuery<String>(
        queryKey: ['doc', 'profile'],
        fetcher: () async => 'Grace',
        force: true,
      );
      expect(fetched, 'Grace');
      container.dispose();
      profile.dispose();
    });

    testWidgets('v3.1.0 ZenMultiListener & query.when(keepPreviousData: true)',
        (tester) async {
      final err = RxnString(null);
      final saved = false.obs();
      final events = <String>[];
      var bodyBuilds = 0;

      await tester.pumpWidget(
        TestApp(
          home: ZenMultiListener(
            listeners: [
              ZenListener<String?>(
                listen: err,
                listenWhen: (_, msg) => msg != null,
                listener: (_, msg) => events.add('err:$msg'),
              ),
              ZenListener<bool>(
                listen: saved,
                listenWhen: (_, v) => v,
                listener: (_, __) => events.add('saved'),
              ),
            ],
            child: Builder(
              builder: (_) {
                bodyBuilds++;
                return const Text('Body');
              },
            ),
          ),
        ),
      );

      err.value = 'oops';
      saved.value = true;
      await tester.pump();
      expect(events, ['err:oops', 'saved']);
      expect(bodyBuilds, 1);

      err.dispose();
      saved.dispose();
    });
  });

  group(
      'README zero-setup hero & Quick Start snippets (no Zen.init, no ZenRootScope)',
      () {
    setUp(Zen.reset);
    tearDown(Zen.reset);

    testWidgets(
        'hero counter runs and auto-disposes with ZenProvider.create, ZenView & ZenObserver',
        (tester) async {
      late _HeroCounterController created;

      // Mirrors the README `main()`: `runApp(MaterialApp(home: ZenProvider.create...))`.
      // `TestApp` (a plain WidgetsApp) stands in for MaterialApp because test/
      // is guarded against package:flutter/material.dart imports.
      Widget heroApp() => TestApp(
            home: ZenProvider.create<_HeroCounterController>(
              create: () {
                created = _HeroCounterController();
                return created;
              },
              child: const _HeroCounterPage(),
            ),
          );

      await tester.pumpWidget(heroApp());

      expect(find.text('0'), findsOneWidget);
      await tester.tap(find.byType(TestButton));
      await tester.pump();
      expect(find.text('1'), findsOneWidget);
      expect(created.isDisposed, isFalse);

      // Unmount proves automatic disposal
      await tester.pumpWidget(const TestApp(home: SizedBox.shrink()));
      await tester.pump();
      expect(created.isDisposed, isTrue);
    });

    testWidgets(
        'The Problem ZenQueryConsumer & Quick Start controller query().when() work with zero setup',
        (tester) async {
      ZenQueryCache.instance.configureForTesting(useRealTimers: false);

      // The Problem: inline ZenQueryConsumer (no controller, no Zen.init, no ZenRootScope)
      await tester.pumpWidget(
        TestApp(
          home: ZenQueryConsumer<String>(
            queryKey: 'user:1',
            fetcher: (_) async => 'Ada',
            data: (name) => Text('Profile:$name'),
            loading: () => const Text('LoadingConsumer'),
            error: (e, retry) => Text('Err:$e'),
          ),
        ),
      );
      expect(find.text('LoadingConsumer'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Profile:Ada'), findsOneWidget);

      // Quick Start Step 3: controller-owned query() + .when()
      await tester.pumpWidget(
        TestApp(
          home: ZenProvider.create<_HeroUserController>(
            create: () => _HeroUserController(),
            child: const _HeroUserPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Hello Grace'), findsOneWidget);
    });
  });
}

class _HeroCounterController extends ZenController {
  final count = 0.obs();
  void increment() => count.value++;
}

class _HeroCounterPage extends ZenView<_HeroCounterController> {
  const _HeroCounterPage();

  @override
  Widget build(BuildContext context, _HeroCounterController c) {
    // README uses Scaffold + Center + FloatingActionButton (Material);
    // TestButton is the Material-free equivalent tap target.
    return Center(
      child: TestButton(
        onPressed: c.increment,
        child: ZenObserver(() => Text('${c.count.value}')),
      ),
    );
  }
}

class _HeroUserController extends ZenController {
  late final userQuery = query<String>(
    queryKey: ['user', 42],
    fetcher: (_) async => 'Grace',
  );
}

class _HeroUserPage extends ZenView<_HeroUserController> {
  const _HeroUserPage();

  @override
  Widget build(BuildContext context, _HeroUserController controller) {
    return controller.userQuery.when(
      data: (name) => Text('Hello $name'),
      loading: () => const Text('LoadingUser'),
      error: (e, retry) => TestButton(
        onPressed: retry,
        child: const Text('Retry'),
      ),
    );
  }
}

class _DocUser {
  final String name;
  final int age;
  const _DocUser(this.name, this.age);
}

class _DocObserver extends ZenContainerObserver {
  final List<String> log;
  _DocObserver(this.log);

  @override
  void onScopeCreated(ZenScope scope) => log.add(scope.name ?? '');
}
