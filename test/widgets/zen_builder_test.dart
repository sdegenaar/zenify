import 'package:flutter/widgets.dart';
import '../widget_test_helpers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';

class TestController extends ZenController {
  int value = 0;
  void increment() {
    value++;
    update();
  }
}

void main() {
  setUp(() {
    Zen.init();
  });
  tearDown(() {
    Zen.reset();
  });

  group('ZenUpdater Core Functionality', () {
    testWidgets('should find existing controller in local scope and rebuild',
        (tester) async {
      final controller = TestController();

      await tester.pumpWidget(
        TestApp(
          home: ZenProvider.create(
            create: () => controller,
            child: ZenUpdater<TestController>(
              builder: (context, ctrl) => Text('Value: ${ctrl.value}'),
            ),
          ),
        ),
      );

      expect(find.text('Value: 0'), findsOneWidget);

      controller.increment();
      await tester.pump();

      expect(find.text('Value: 1'), findsOneWidget);
    });

    testWidgets('should handle missing controller gracefully with onError',
        (tester) async {
      await tester.pumpWidget(
        TestApp(
          home: ZenUpdater<TestController>(
            onError: (error) => Text('Error Caught'),
            builder: (context, ctrl) => Text('Value: ${ctrl.value}'),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Error Caught'), findsOneWidget);
    });
  });

  group('ZenUpdater Scoping', () {
    testWidgets('should respect nearest scope over outer scope',
        (tester) async {
      await tester.pumpWidget(
        TestApp(
          home: ZenProvider.create<TestController>(
            create: () => TestController()..value = 10,
            child: ZenProvider.create<TestController>(
              create: () => TestController()..value = 20,
              child: ZenUpdater<TestController>(
                builder: (context, ctrl) => Text('Value: ${ctrl.value}'),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Value: 20'), findsOneWidget);
    });
  });
}
