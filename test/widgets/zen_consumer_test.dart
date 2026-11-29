import 'package:flutter/widgets.dart';
import '../widget_test_helpers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';

class TestService extends ZenController {
  final String name;
  bool disposed = false;
  TestService(this.name);

  @override
  void onClose() {
    disposed = true;
    super.onClose();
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

  group('ZenConsumer Widget Tests', () {
    testWidgets('should find and provide existing dependency', (tester) async {
      final testService = TestService('test-service');

      bool builderCalled = false;
      TestService? receivedService;

      await tester.pumpWidget(
        TestApp(
          home: ZenProvider.create<TestService>(
            create: () => testService,
            child: ZenConsumer<TestService>(
              builder: (context, service) {
                builderCalled = true;
                receivedService = service;
                return Text(service.name);
              },
            ),
          ),
        ),
      );

      expect(builderCalled, isTrue);
      expect(receivedService, same(testService));
      expect(find.text('test-service'), findsOneWidget);
    });

    testWidgets('should handle missing dependency by throwing (fail fast)',
        (tester) async {
      bool errorHandlerCalled = false;
      FlutterError.onError = (FlutterErrorDetails details) {
        errorHandlerCalled = true;
      };

      await tester.pumpWidget(
        TestApp(
          home: Builder(
            builder: (context) {
              return ZenConsumer<TestService>(
                builder: (context, service) => Text(service.name),
              );
            },
          ),
        ),
      );

      expect(errorHandlerCalled, isTrue);
      FlutterError.onError = FlutterError.dumpErrorToConsole;
    });

    testWidgets('should find dependency with specific tag', (tester) async {
      final service1 = TestService('service-1');
      final service2 = TestService('service-2');

      final scope = Zen.createScope(name: 'TaggedScope');
      scope.put<TestService>(service1, tag: 'tag1');
      scope.put<TestService>(service2, tag: 'tag2');

      await tester.pumpWidget(
        TestApp(
          home: ZenProvider(
            scope: scope,
            child: ZenConsumer<TestService>(
              tag: 'tag2',
              builder: (context, service) => Text(service.name),
            ),
          ),
        ),
      );

      expect(find.text('service-2'), findsOneWidget);
    });

    testWidgets('should handle scope hierarchy via context extension',
        (tester) async {
      await tester.pumpWidget(
        TestApp(
          home: ZenProvider.create<TestService>(
            create: () => TestService('hierarchical-service'),
            child: ZenConsumer<TestService>(
              builder: (context, svc) => Text(svc.name),
            ),
          ),
        ),
      );

      expect(find.text('hierarchical-service'), findsOneWidget);
    });
  });
}
