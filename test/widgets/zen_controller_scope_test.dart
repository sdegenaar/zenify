import 'package:flutter/widgets.dart';
import '../widget_test_helpers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';

class CounterController extends ZenController {
  int count = 0;
  void increment() {
    count++;
    update();
  }
}

class DependentController extends ZenController {
  late final CounterController counter;

  @override
  void onInit() {
    super.onInit();
    counter = Zen.find<CounterController>();
  }

  void incrementCounter() {
    counter.increment();
    update();
  }
}

void main() {
  setUp(() {
    Zen.init();
    ZenConfig.logLevel = ZenLogLevel.none;
  });

  tearDown(() {
    Zen.reset();
  });

  group('ZenProvider.create Tests', () {
    testWidgets('should create controller and make it available to children',
        (tester) async {
      bool controllerCreated = false;

      await tester.pumpWidget(
        TestApp(
          home: ZenProvider.create<CounterController>(
            create: () {
              controllerCreated = true;
              return CounterController();
            },
            child: ZenUpdater<CounterController>(
              builder: (context, controller) {
                return Text('Count: ${controller.count}');
              },
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(controllerCreated, isTrue);
      expect(find.text('Count: 0'), findsOneWidget);

      final BuildContext context = tester.element(find.byType(Text));
      final controller = context.controller<CounterController>();

      controller.increment();
      await tester.pump();
      expect(find.text('Count: 1'), findsOneWidget);
    });

    testWidgets(
        'should automatically dispose controller when widget is removed',
        (tester) async {
      bool disposerCalled = false;

      await tester.pumpWidget(
        TestApp(
          home: ZenProvider.create<CounterController>(
            create: () {
              final controller = CounterController();
              controller.addDisposer(() => disposerCalled = true);
              return controller;
            },
            child: const Text('Scope'),
          ),
        ),
      );

      final BuildContext context = tester.element(find.byType(Text));
      final controller = context.controller<CounterController>();
      expect(controller, isNotNull);
      expect(disposerCalled, isFalse);

      await tester.pumpWidget(const TestApp(home: Text('Different Widget')));
      await tester.pumpAndSettle();

      expect(disposerCalled, isTrue);
      expect(Zen.findOrNull<CounterController>(), isNull);
    });

    testWidgets(
        'context.controller and context.controllerOrNull support listen: false in initState and callbacks without subscribing',
        (tester) async {
      final scopeA = ZenScope(name: 'CtrlScopeA');
      final scopeB = ZenScope(name: 'CtrlScopeB');
      final ctrlA = CounterController()..count = 10;
      final ctrlB = CounterController()..count = 20;
      final taggedA = CounterController()..count = 99;
      scopeA.put<CounterController>(ctrlA);
      scopeA.put<CounterController>(taggedA, tag: 'secondary');
      scopeB.put<CounterController>(ctrlB);
      addTearDown(() {
        scopeA.dispose();
        scopeB.dispose();
      });

      var listeningBuilds = 0;
      var nonListeningBuilds = 0;
      CounterController? initCtrl;
      CounterController? initTagged;
      DependentController? initMissing;
      CounterController? callbackCtrl;
      DependentController? callbackMissing;

      final probeTree = Column(
        children: [
          _ControllerListenProbe(
            listen: true,
            onBuild: () => listeningBuilds++,
          ),
          _ControllerListenProbe(
            listen: false,
            onInit: (context) {
              initCtrl = context.controller<CounterController>(listen: false);
              initTagged = context.controllerOrNull<CounterController>(
                tag: 'secondary',
                listen: false,
              );
              initMissing = context.controllerOrNull<DependentController>(
                listen: false,
              );
            },
            onBuild: () => nonListeningBuilds++,
            onPressed: (context) {
              callbackCtrl =
                  context.controller<CounterController>(listen: false);
              callbackMissing = context.controllerOrNull<DependentController>(
                listen: false,
              );
            },
          ),
        ],
      );

      await tester.pumpWidget(
        TestApp(home: ZenProvider(scope: scopeA, child: probeTree)),
      );

      expect(initCtrl, same(ctrlA));
      expect(initTagged, same(taggedA));
      expect(initMissing, isNull);
      expect(listeningBuilds, 1);
      expect(nonListeningBuilds, 1);

      // Swap ancestor scope: listen: true rebuilds, listen: false does NOT.
      await tester.pumpWidget(
        TestApp(home: ZenProvider(scope: scopeB, child: probeTree)),
      );

      expect(listeningBuilds, 2);
      expect(nonListeningBuilds, 1);

      await tester.tap(find.text('CtrlAction'));
      await tester.pump();
      expect(callbackCtrl, same(ctrlB));
      expect(callbackMissing, isNull);
    });

    testWidgets(
        'context.controllerOrNull returns null and context.controller throws when scope or controller is absent',
        (tester) async {
      CounterController? noScope;
      Object? caughtNoScope;
      await tester.pumpWidget(
        TestApp(
          home: Builder(
            builder: (context) {
              noScope =
                  context.controllerOrNull<CounterController>(listen: false);
              try {
                context.controller<CounterController>(listen: false);
              } catch (e) {
                caughtNoScope = e;
              }
              return const Text('NoScope');
            },
          ),
        ),
      );

      expect(noScope, isNull);
      expect(caughtNoScope, isA<ZenControllerNotFoundException>());

      final emptyScope = ZenScope(name: 'EmptyCtrlScope');
      addTearDown(emptyScope.dispose);
      CounterController? absentInScope;
      Object? caughtAbsent;

      await tester.pumpWidget(
        TestApp(
          home: ZenProvider(
            scope: emptyScope,
            child: Builder(
              builder: (context) {
                absentInScope = context.controllerOrNull<CounterController>();
                try {
                  context.controller<CounterController>();
                } catch (e) {
                  caughtAbsent = e;
                }
                return const Text('EmptyScope');
              },
            ),
          ),
        ),
      );

      expect(absentInScope, isNull);
      expect(caughtAbsent, isA<ZenControllerNotFoundException>());
    });
  });
}

class _ControllerListenProbe extends StatefulWidget {
  final bool listen;
  final void Function(BuildContext context)? onInit;
  final VoidCallback onBuild;
  final void Function(BuildContext context)? onPressed;

  const _ControllerListenProbe({
    required this.listen,
    this.onInit,
    required this.onBuild,
    this.onPressed,
  });

  @override
  State<_ControllerListenProbe> createState() => _ControllerListenProbeState();
}

class _ControllerListenProbeState extends State<_ControllerListenProbe> {
  @override
  void initState() {
    super.initState();
    widget.onInit?.call(context);
  }

  @override
  Widget build(BuildContext context) {
    widget.onBuild();
    final ctrl = context.controller<CounterController>(listen: widget.listen);
    if (widget.onPressed != null) {
      return TestButton(
        onPressed: () => widget.onPressed!(context),
        child: const Text('CtrlAction'),
      );
    }
    return Text('count=${ctrl.count}');
  }
}
