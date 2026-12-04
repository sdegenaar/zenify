// test/widgets/zen_widgets_hardening_test.dart
import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';
import '../widget_test_helpers.dart';

class _TagController extends ZenController {
  final String label;
  int value = 0;

  _TagController(this.label);

  void bump([List<String>? ids]) {
    value++;
    update(ids);
  }
}

class _ModC extends ZenModule {
  final List<String> log;
  _ModC(this.log);

  @override
  String get name => 'ModC';

  @override
  void register(ZenScope scope) {
    log.add('reg:C');
    scope.put<String>('fromC', tag: 'c');
  }

  @override
  Future<void> onInit(ZenScope scope) async {
    log.add('init:C');
  }

  @override
  Future<void> onDispose(ZenScope scope) async {
    log.add('dispose:C');
  }
}

class _ModB extends ZenModule {
  final List<String> log;
  final _ModC modC;
  _ModB(this.log, this.modC);

  @override
  String get name => 'ModB';

  @override
  List<ZenModule> get dependencies => [modC];

  @override
  void register(ZenScope scope) {
    log.add('reg:B');
    final cVal = scope.find<String>(tag: 'c');
    scope.put<String>('$cVal+B', tag: 'b');
  }

  @override
  Future<void> onInit(ZenScope scope) async {
    log.add('init:B');
  }

  @override
  Future<void> onDispose(ZenScope scope) async {
    log.add('dispose:B');
  }
}

class _ModA extends ZenModule {
  final List<String> log;
  final _ModB modB;
  _ModA(this.log, this.modB);

  @override
  String get name => 'ModA';

  @override
  List<ZenModule> get dependencies => [modB];

  @override
  void register(ZenScope scope) {
    log.add('reg:A');
    final bVal = scope.find<String>(tag: 'b');
    scope.put<String>('$bVal+A', tag: 'a');
  }

  @override
  Future<void> onInit(ZenScope scope) async {
    log.add('init:A');
  }

  @override
  Future<void> onDispose(ZenScope scope) async {
    log.add('dispose:A');
  }
}

class _AsyncCompleterModule extends ZenModule {
  final Completer<void> initGate;
  bool postAwaitReached = false;

  _AsyncCompleterModule(this.initGate);

  @override
  String get name => 'AsyncModule';

  @override
  void register(ZenScope scope) {}

  @override
  Future<void> onInit(ZenScope scope) async {
    await initGate.future;
    postAwaitReached = true;
  }
}

class _FlakyRetryModule extends ZenModule {
  int attempts = 0;
  final List<ZenScope> createdScopes = [];

  @override
  String get name => 'FlakyModule';

  @override
  void register(ZenScope scope) {
    createdScopes.add(scope);
    attempts++;
    if (attempts == 1) {
      throw Exception('first attempt failed');
    }
    scope.put<String>('recovered', tag: 'status');
  }
}

class _PlainServiceClass extends ZenService {}

void main() {
  setUp(() async {
    await Zen.init(registerDevTools: false);
    ZenQueryCache.instance.configureForTesting(useRealTimers: false);
  });

  tearDown(Zen.reset);

  group('ZenObserver disposal safety', () {
    testWidgets(
        'unmounting after tracked Rx is already disposed does not throw',
        (tester) async {
      final rx = 'hello'.obs();
      await tester.pumpWidget(
        TestApp(home: ZenObserver(() => Text(rx.value))),
      );
      expect(find.text('hello'), findsOneWidget);

      // Dispose Rx while widget is still mounted, then unmount widget
      rx.dispose();
      await tester.pumpWidget(const TestApp(home: SizedBox.shrink()));
      expect(tester.takeException(), isNull);
    });
  });

  group('ZenProvider hardening & didUpdateWidget', () {
    testWidgets(
        'resolves transitive dependencies, calls onDispose on unmount, and handles scope swaps in didUpdateWidget',
        (tester) async {
      final log = <String>[];
      final modA = _ModA(log, _ModB(log, _ModC(log)));
      late ZenScope captured;

      await tester.pumpWidget(
        TestApp(
          home: ZenProvider(
            moduleBuilder: () => modA,
            child: Builder(
              builder: (ctx) {
                captured = ctx.zenScopeRequired;
                return Text(captured.findOrNull<String>(tag: 'a') ?? 'missing');
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('fromC+B+A'), findsOneWidget);
      expect(log, ['reg:C', 'reg:B', 'reg:A', 'init:C', 'init:B', 'init:A']);

      // Unmount triggers module onDispose in reverse order
      await tester.pumpWidget(const TestApp(home: SizedBox.shrink()));
      expect(log.sublist(6), ['dispose:A', 'dispose:B', 'dispose:C']);
      expect(captured.isDisposed, isTrue);

      // Test didUpdateWidget: external scope A -> external scope B -> moduleBuilder
      final scope1 = ZenScope(name: 'Scope1')..put<String>('one', tag: 'val');
      final scope2 = ZenScope(name: 'Scope2')..put<String>('two', tag: 'val');
      ZenScope? activeScope = scope1;
      bool useModule = false;

      await tester.pumpWidget(
        TestApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              final provider = useModule
                  ? ZenProvider(
                      moduleBuilder: () => _ModC([]),
                      child: Builder(
                        builder: (c) =>
                            Text(c.zenScopeRequired.find<String>(tag: 'c')),
                      ),
                    )
                  : ZenProvider(
                      scope: activeScope,
                      child: Builder(
                        builder: (c) =>
                            Text(c.zenScopeRequired.find<String>(tag: 'val')),
                      ),
                    );
              return Column(
                children: [
                  provider,
                  TestButton(
                    onPressed: () => setState(() => activeScope = scope2),
                    child: const Text('toScope2'),
                  ),
                  TestButton(
                    onPressed: () => setState(() {
                      activeScope = null;
                      useModule = true;
                    }),
                    child: const Text('toModule'),
                  ),
                ],
              );
            },
          ),
        ),
      );
      expect(find.text('one'), findsOneWidget);

      await tester.tap(find.text('toScope2'));
      await tester.pump();
      expect(find.text('two'), findsOneWidget);

      await tester.tap(find.text('toModule'));
      await tester.pumpAndSettle();
      expect(find.text('fromC'), findsOneWidget);

      scope1.dispose();
      scope2.dispose();
    });

    testWidgets('unmounting during async module onInit aborts cleanly',
        (tester) async {
      final gate = Completer<void>();
      final mod = _AsyncCompleterModule(gate);

      await tester.pumpWidget(
        TestApp(
          home: ZenProvider(
            moduleBuilder: () => mod,
            child: const Text('loading'),
          ),
        ),
      );

      // Unmount before gate completes
      await tester.pumpWidget(const TestApp(home: SizedBox.shrink()));
      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('ZenRoute hardening', () {
    testWidgets(
        'resolves transitive module dependencies and disposes old scope on retry',
        (tester) async {
      final log = <String>[];
      final modA = _ModA(log, _ModB(log, _ModC(log)));

      await tester.pumpWidget(
        TestApp(
          home: ZenRoute(
            moduleBuilder: () => modA,
            page: Builder(
              builder: (ctx) =>
                  Text(ctx.zenScopeRequired.find<String>(tag: 'a')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('fromC+B+A'), findsOneWidget);

      // Retry scenario: first attempt fails, retry disposes first scope and succeeds
      final flaky = _FlakyRetryModule();
      await tester.pumpWidget(
        TestApp(
          home: ZenRoute(
            key: const ValueKey('flaky-route'),
            moduleBuilder: () => flaky,
            page: Builder(
              builder: (ctx) =>
                  Text(ctx.zenScopeRequired.find<String>(tag: 'status')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Failed to load module'), findsOneWidget);
      expect(flaky.createdScopes.length, 1);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('recovered'), findsOneWidget);
      expect(flaky.createdScopes.length, 2);
      expect(flaky.createdScopes[0].isDisposed, isTrue);
      expect(flaky.createdScopes[1].isDisposed, isFalse);
    });

    testWidgets(
        'default loading fallback adapts to light and dark brightness and isolates spinner repaints',
        (tester) async {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        final gate = Completer<void>();
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(platformBrightness: brightness),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: ZenRoute(
                key: ValueKey('route-$brightness'),
                moduleBuilder: () => _AsyncCompleterModule(gate),
                page: const Text('done'),
              ),
            ),
          ),
        );

        final coloredBox = tester.widget<ColoredBox>(find.byType(ColoredBox));
        expect(
          coloredBox.color,
          brightness == Brightness.dark
              ? const Color(0xFF121212)
              : const Color(0xFFFFFFFF),
        );
        expect(find.byType(ZenLoadingIndicator), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(ZenLoadingIndicator),
            matching: find.byType(RepaintBoundary),
          ),
          findsOneWidget,
        );

        gate.complete();
        await tester.pumpAndSettle();
        expect(find.text('done'), findsOneWidget);
      }
    });
  });

  group('ZenConsumer & ZenUpdater didUpdateWidget', () {
    testWidgets(
        'ZenConsumer and ZenUpdater re-resolve when tag/id changes and handle missing tag',
        (tester) async {
      final scope = ZenScope(name: 'UpdateScope');
      final c1 = _TagController('first');
      final c2 = _TagController('second');
      scope.put(c1, tag: 't1');
      scope.put(c2, tag: 't2');

      String currentTag = 't1';
      String currentId = 'id1';

      await tester.pumpWidget(
        TestApp(
          home: ZenProvider(
            scope: scope,
            child: StatefulBuilder(
              builder: (context, setState) => Column(
                children: [
                  ZenConsumer<_TagController>(
                    tag: currentTag == 'missing' ? 't2' : currentTag,
                    builder: (_, ctrl) => Text('consumer:${ctrl.label}'),
                  ),
                  ZenUpdater<_TagController>(
                    tag: currentTag,
                    id: currentId,
                    builder: (_, ctrl) =>
                        Text('updater:${ctrl.label}:${ctrl.value}'),
                    onError: (e) => const Text('updater:error'),
                  ),
                  TestButton(
                    onPressed: () => setState(() {
                      currentTag = 't2';
                      currentId = 'id2';
                    }),
                    child: const Text('switchToT2'),
                  ),
                  TestButton(
                    onPressed: () => setState(() => currentTag = 'missing'),
                    child: const Text('switchToMissing'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('consumer:first'), findsOneWidget);
      expect(find.text('updater:first:0'), findsOneWidget);

      await tester.tap(find.text('switchToT2'));
      await tester.pump();
      expect(find.text('consumer:second'), findsOneWidget);
      expect(find.text('updater:second:0'), findsOneWidget);

      c2.bump(['id2']);
      await tester.pump();
      expect(find.text('updater:second:1'), findsOneWidget);

      // Switching to missing tag triggers catch -> detaches listener from c2 cleanly
      await tester.tap(find.text('switchToMissing'));
      await tester.pump();
      expect(find.text('updater:error'), findsOneWidget);

      // Updating c2 afterwards should not throw or rebuild updater
      c2.bump(['id2']);
      await tester.pump();
      expect(find.text('updater:error'), findsOneWidget);

      scope.dispose();
    });
  });

  group('ZenQueryConsumer keepPreviousData & tags', () {
    testWidgets(
        'keepPreviousData preserves old data while switching key without crashing on disposed old query',
        (tester) async {
      final page2Completer = Completer<String>();
      int page = 1;

      await tester.pumpWidget(
        TestApp(
          home: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                ZenQueryConsumer<String>(
                  queryKey: 'page:$page',
                  tags: const ['paged'],
                  keepPreviousData: true,
                  fetcher: (_) => page == 1
                      ? Future.value('Page 1 Data')
                      : page2Completer.future,
                  data: (d) => Text(d),
                  loading: () => const Text('LOADING'),
                ),
                TestButton(
                  onPressed: () => setState(() => page = 2),
                  child: const Text('nextPage'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Page 1 Data'), findsOneWidget);
      expect(ZenQueryCache.instance.getKeysByTag('paged'), contains('page:1'));

      // Switch to page 2 while page 2 is still loading
      await tester.tap(find.text('nextPage'));
      await tester.pump();

      // Should keep showing Page 1 Data with zero crash!
      expect(find.text('Page 1 Data'), findsOneWidget);
      expect(find.text('LOADING'), findsNothing);
      expect(tester.takeException(), isNull);

      page2Completer.complete('Page 2 Data');
      await tester.pumpAndSettle();
      expect(find.text('Page 2 Data'), findsOneWidget);
    });
  });

  group('ZenStreamQueryBuilder & ZenScopeInspector hardening', () {
    testWidgets(
        'ZenStreamQueryBuilder detaches safely if stream query disposed early',
        (tester) async {
      final ctrl = StreamController<String>.broadcast();
      final query = ZenStreamQuery<String>(
        queryKey: 'early-dispose-stream',
        streamFn: () => ctrl.stream,
        initialData: 'init',
      );

      await tester.pumpWidget(
        TestApp(
          home: ZenStreamQueryBuilder<String>(
            query: query,
            builder: (_, data) => Text(data),
          ),
        ),
      );
      expect(find.text('init'), findsOneWidget);

      // Dispose query before unmounting widget
      query.dispose();
      await tester.pumpWidget(const TestApp(home: SizedBox.shrink()));
      expect(tester.takeException(), isNull);
      await ctrl.close();
    });

    test('ZenScopeInspector classifies ZenService subclasses under services',
        () {
      final scope = ZenScope(name: 'InspectSvc');
      scope.put(_PlainServiceClass());
      scope.put(_TagController('c'));

      final breakdown = ZenScopeInspector.getDependencyBreakdown(scope);
      expect(breakdown['services'], contains('_PlainServiceClass'));
      expect(breakdown['controllers'], contains('_TagController'));
      expect(breakdown['controllers'], isNot(contains('_PlainServiceClass')));

      scope.dispose();
    });
  });
}
