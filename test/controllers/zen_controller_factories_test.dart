// test/controllers/zen_controller_factories_test.dart
import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';
import '../widget_test_helpers.dart';

class _GlobalCounterService extends ZenService {
  final count = 1.obs();
}

class _FactoryController extends ZenController {
  final price = 10.obs();
  final qty = 2.obs();
  final _streamCtrl = StreamController<String>.broadcast();

  // Evaluated lazily on first read (even inside build() after onReady())
  late final total = obsComputed(() => price.value * qty.value);

  late final globalDerived =
      obsComputed(() => Zen.find<_GlobalCounterService>().count.value * 10);

  late final userQuery = query<String>(
    queryKey: 'factory:user',
    tags: const ['factory'],
    fetcher: (_) async => 'Ada',
    config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
  );

  late final feedQuery = infiniteQuery<String>(
    queryKey: 'factory:feed',
    tags: const ['factory'],
    initialPageParam: 1,
    infiniteFetcher: (page, _) async => 'page-$page',
    getNextPageParam: (last, all) => all.length < 2 ? all.length + 1 : null,
    config: const ZenQueryConfig(refetchOnMount: RefetchBehavior.never),
  );

  late final chatStream = streamQuery<String>(
    queryKey: ['factory', 'chat'],
    tags: const ['factory'],
    streamFn: () => _streamCtrl.stream,
  );

  late final saveMutation = mutation<String, String>(
    mutationKey: 'factory:save',
    mutationFn: (name) async => 'saved:$name',
  );

  void emitChat(String msg) => _streamCtrl.add(msg);

  @override
  void onClose() {
    _streamCtrl.close();
    super.onClose();
  }
}

class _FactoryView extends ZenView<_FactoryController> {
  const _FactoryView();

  @override
  Widget build(BuildContext context, _FactoryController controller) {
    // Access all late final factories for the first time during build()
    // (after controller.onInit() and controller.onReady() have already completed)
    controller.userQuery;
    controller.feedQuery;
    controller.chatStream;
    controller.saveMutation;
    return ZenObserver(
      () => Text('${controller.total.value}:${controller.globalDerived.value}'),
    );
  }
}

void main() {
  setUp(() async {
    await Zen.init(registerDevTools: false);
    ZenQueryCache.instance.configureForTesting(useRealTimers: false);
    Zen.put(_GlobalCounterService());
  });

  tearDown(Zen.reset);

  group('ZenController explicit auto-tracked factories', () {
    testWidgets(
        'late final computed, query, infiniteQuery, streamQuery, and mutation auto-dispose even when first read in build()',
        (tester) async {
      final scope = ZenScope(name: 'FactoryScope');
      final controller = _FactoryController();
      scope.put(controller);

      await tester.pumpWidget(
        TestApp(
          home: ZenProvider(
            scope: scope,
            child: const _FactoryView(),
          ),
        ),
      );

      expect(find.text('20:10'), findsOneWidget);
      expect(controller.computedObjectCount, 2);
      expect(controller.childControllerCount, 4);
      expect(controller.getResourceStats()['computed_objects'], 2);

      // Verify reactive computed updates
      controller.qty.value = 3;
      Zen.find<_GlobalCounterService>().count.value = 4;
      await tester.pump();
      expect(find.text('30:40'), findsOneWidget);

      // Exercise queries & mutation
      expect(await controller.userQuery.fetch(), 'Ada');
      expect(await controller.feedQuery.fetch(), ['page-1']);
      controller.emitChat('hi');
      await tester.pump();
      expect(controller.chatStream.data.value, 'hi');
      expect(await controller.saveMutation.mutate('Ada'), 'saved:Ada');

      // Capture references before disposal
      final totalComputed = controller.total;
      final globalComputed = controller.globalDerived;
      final uq = controller.userQuery;
      final fq = controller.feedQuery;
      final cs = controller.chatStream;
      final sm = controller.saveMutation;

      // Disposing scope disposes controller and ALL tracked factories
      await tester.pumpWidget(const TestApp(home: SizedBox.shrink()));
      scope.dispose();

      expect(controller.isDisposed, true);
      expect(totalComputed.isDisposed, true);
      expect(globalComputed.isDisposed, true);
      expect(uq.isDisposed, true);
      expect(fq.isDisposed, true);
      expect(cs.isDisposed, true);
      expect(sm.isDisposed, true);
    });

    test('trackComputed tracks external computed without duplicates', () {
      final ctrl = _FactoryController();
      final src = 5.obs();
      final ext = computed(() => src.value * 2);

      ctrl.trackComputed(ext);
      ctrl.trackComputed(ext); // duplicate ignored
      expect(ctrl.computedObjectCount, 1);

      ctrl.dispose();
      expect(ext.isDisposed, true);

      // trackComputed on disposed controller is a safe no-op
      final ext2 = computed(() => src.value + 1);
      ctrl.trackComputed(ext2);
      expect(ext2.isDisposed, false);
      ext2.dispose();
      src.dispose();
    });

    test(
        'all factory methods throw StateError on disposed controller without leaking cache entries',
        () {
      final ctrl = _FactoryController();
      ctrl.dispose();

      expect(() => ctrl.obsComputed(() => 1), throwsStateError);
      expect(
        () => ctrl.query<int>(queryKey: 'disposed:q', fetcher: (_) async => 1),
        throwsStateError,
      );
      expect(
        () => ctrl.infiniteQuery<int>(
          queryKey: 'disposed:iq',
          infiniteFetcher: (_, __) async => 1,
          getNextPageParam: (_, __) => null,
        ),
        throwsStateError,
      );
      expect(
        () => ctrl.streamQuery<int>(
          queryKey: 'disposed:sq',
          streamFn: () => const Stream.empty(),
        ),
        throwsStateError,
      );
      expect(
        () => ctrl.mutation<int, int>(mutationFn: (v) async => v),
        throwsStateError,
      );

      expect(ZenQueryCache.instance.getQuery('disposed:q'), isNull);
      expect(ZenQueryCache.instance.getQuery('disposed:iq'), isNull);
      expect(ZenQueryCache.instance.getStreamQuery('disposed:sq'), isNull);
    });
  });
}
