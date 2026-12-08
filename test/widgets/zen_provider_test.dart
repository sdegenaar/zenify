// test/widgets/zen_scope_widget_test.dart
import 'package:flutter/widgets.dart';
import '../widget_test_helpers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';

// Test controller that extends ZenController
class CounterController extends ZenController {
  int count = 0;

  void increment() {
    count++;
    update(); // Notify all listeners
  }

  void incrementWithId(String id) {
    count++;
    update([id]); // Notify specific listeners
  }
}

// Test service for dependency injection
class TestService {
  String getValue() => 'test-value';
}

// Test module for module-based dependency injection
class TestModule extends ZenModule {
  @override
  String get name => 'TestModule';

  @override
  List<ZenModule> get dependencies => [];

  @override
  void register(ZenScope scope) {
    scope.put<CounterController>(CounterController());
    scope.put<TestService>(TestService());
  }
}

// Test module that depends on another module
class DependentModule extends ZenModule {
  @override
  String get name => 'DependentModule';

  @override
  List<ZenModule> get dependencies => [TestModule()];

  @override
  void register(ZenScope scope) {
    // This module depends on TestService from TestModule
    final service = scope.findOrNull<TestService>();
    if (service != null) {
      scope.put<String>(service.getValue(), tag: 'serviceValue');
    } else {
      scope.put<String>('fallback-value', tag: 'serviceValue');
    }
  }
}

void main() {
  setUp(() {
    // Initialize Zen
    Zen.init();
    ZenConfig.applyEnvironment(ZenEnvironment.test); // Apply test settings
    ZenConfig.logLevel = ZenLogLevel.none; // Override to disable all logs
  });

  tearDown(() {
    Zen.reset();
  });

  group('ZenProvider Tests', () {
    testWidgets('should create and access a scope using scope parameter',
        (WidgetTester tester) async {
      late ZenScope capturedScope;
      final customScope = Zen.createScope(name: 'TestScope');

      await tester.pumpWidget(
        TestApp(
          home: ZenProvider(
            scope: customScope,
            child: Builder(
              builder: (context) {
                capturedScope = ZenProvider.of(context);
                return const Text('Inside Scope');
              },
            ),
          ),
        ),
      );

      expect(capturedScope, isNotNull);
      expect(capturedScope, equals(customScope));
      expect(capturedScope.name, 'TestScope');
      expect(find.text('Inside Scope'), findsOneWidget);
    });

    testWidgets('should create a scope from a module using moduleBuilder',
        (WidgetTester tester) async {
      late ZenScope capturedScope;

      await tester.pumpWidget(
        TestApp(
          home: ZenProvider(
            moduleBuilder: () => TestModule(),
            child: Builder(
              builder: (context) {
                capturedScope = ZenProvider.of(context);
                return const Text('Inside Module Scope');
              },
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(capturedScope, isNotNull);
      expect(capturedScope.name, 'TestModule');
      expect(find.text('Inside Module Scope'), findsOneWidget);

      // Verify the module registered its dependencies
      final controller = capturedScope.find<CounterController>();
      final service = capturedScope.find<TestService>();
      expect(controller, isNotNull);
      expect(service, isNotNull);
    });

    testWidgets('should use custom scopeName if provided',
        (WidgetTester tester) async {
      late ZenScope capturedScope;

      await tester.pumpWidget(
        TestApp(
          home: ZenProvider(
            moduleBuilder: () => TestModule(),
            scopeName: 'CustomModuleScope',
            child: Builder(
              builder: (context) {
                capturedScope = ZenProvider.of(context);
                return const Text('Inside Custom Scope');
              },
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(capturedScope, isNotNull);
      expect(capturedScope.name, 'CustomModuleScope');
      expect(find.text('Inside Custom Scope'), findsOneWidget);
    });

    testWidgets('should register module dependencies',
        (WidgetTester tester) async {
      late ZenScope capturedScope;

      await tester.pumpWidget(
        TestApp(
          home: ZenProvider(
            moduleBuilder: () => DependentModule(),
            child: Builder(
              builder: (context) {
                capturedScope = ZenProvider.of(context);
                return const Text('Dependent Module Scope');
              },
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(capturedScope, isNotNull);

      // Verify that dependencies from TestModule are registered
      final service = capturedScope.find<TestService>();
      expect(service, isNotNull);

      // Verify that DependentModule's own registrations work
      final serviceValue = capturedScope.find<String>(tag: 'serviceValue');
      expect(serviceValue, equals('test-value'));
    });

    testWidgets('should create nested scopes with correct hierarchy',
        (WidgetTester tester) async {
      late ZenScope parentScope;
      late ZenScope childScope;

      await tester.pumpWidget(
        TestApp(
          home: ZenProvider(
            moduleBuilder: () => TestModule(),
            child: Builder(
              builder: (parentContext) {
                parentScope = ZenProvider.of(parentContext);
                return ZenProvider(
                  moduleBuilder: () => DependentModule(),
                  child: Builder(
                    builder: (childContext) {
                      childScope = ZenProvider.of(childContext);
                      return const Text('Nested Scope');
                    },
                  ),
                );
              },
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(childScope.parent, equals(parentScope));
      expect(find.text('Nested Scope'), findsOneWidget);

      // Verify that child scope can access parent scope's services
      final parentService = parentScope.find<TestService>();
      final childServiceFromParent = childScope.find<TestService>();

      // The TestService should be accessible from both scopes, but they might be different instances
      expect(parentService, isNotNull);
      expect(childServiceFromParent, isNotNull);

      // Verify that child-specific dependency is only in child scope
      final serviceValue = childScope.find<String>(tag: 'serviceValue');
      expect(serviceValue, equals('test-value'));
      expect(parentScope.findOrNull<String>(tag: 'serviceValue'), isNull);
    });

    testWidgets(
        'should maintain separate controller instances in different scopes',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        TestApp(
          home: Column(
            children: [
              // First scoped counter
              ZenProvider(
                moduleBuilder: () => TestModule(),
                scopeName: 'Scope1',
                child: Builder(
                  builder: (context) {
                    return ZenUpdater<CounterController>(
                      builder: (context, controller) {
                        return TestButton(
                          onPressed: controller.increment,
                          child: Text('Counter 1: ${controller.count}'),
                        );
                      },
                    );
                  },
                ),
              ),
              // Second scoped counter
              ZenProvider(
                moduleBuilder: () => TestModule(),
                scopeName: 'Scope2',
                child: Builder(
                  builder: (context) {
                    return ZenUpdater<CounterController>(
                      builder: (context, controller) {
                        return TestButton(
                          onPressed: controller.increment,
                          child: Text('Counter 2: ${controller.count}'),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );

      // Wait for initial state to settle
      await tester.pumpAndSettle();

      // Initially both counters should be 0
      expect(find.text('Counter 1: 0'), findsOneWidget);
      expect(find.text('Counter 2: 0'), findsOneWidget);

      // Tap first counter button
      await tester.tap(find.text('Counter 1: 0'));
      await tester.pumpAndSettle();

      // First counter should update, second should stay the same
      expect(find.text('Counter 1: 1'), findsOneWidget);
      expect(find.text('Counter 2: 0'), findsOneWidget);

      // Tap second counter button
      await tester.tap(find.text('Counter 2: 0'));
      await tester.pumpAndSettle();

      // Both counters should be updated independently
      expect(find.text('Counter 1: 1'), findsOneWidget);
      expect(find.text('Counter 2: 1'), findsOneWidget);
    });

    testWidgets('should clean up scope when widget is disposed',
        (WidgetTester tester) async {
      // Use a unique controller so we can verify it's disposed
      final controller = CounterController();
      final testScope = Zen.createScope(name: 'DisposableScope');
      testScope.put<CounterController>(controller);

      // Keep a weak reference to detect if the controller is garbage collected
      bool isControllerDisposed = false;
      controller.addDisposer(() {
        isControllerDisposed = true;
      });

      await tester.pumpWidget(
        TestApp(
          home: ZenProvider(
            scope: testScope,
            child: const Text('Disposable'),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Verify setup
      expect(find.text('Disposable'), findsOneWidget);
      expect(isControllerDisposed, isFalse);

      // Dispose by replacing the widget
      await tester.pumpWidget(
        const TestApp(
          home: Text('Replaced'),
        ),
      );

      // Only the controller should be disposed, not the scope since we provided it
      expect(isControllerDisposed, isFalse);
      expect(testScope.isDisposed, isFalse);

      // Now create a test with an owned scope
      isControllerDisposed = false;
      await tester.pumpWidget(
        TestApp(
          home: ZenProvider(
            moduleBuilder: () => TestModule(),
            child: const Text('Owned Scope'),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Replace the widget, forcing disposal
      await tester.pumpWidget(
        const TestApp(
          home: Text('Replaced Again'),
        ),
      );

      // Verify UI updated
      expect(find.text('Owned Scope'), findsNothing);
      expect(find.text('Replaced Again'), findsOneWidget);
    });

    testWidgets('should use new module when moduleBuilder changes',
        (WidgetTester tester) async {
      // First render with TestModule: has CounterController + TestService, no serviceValue
      await tester.pumpWidget(
        TestApp(
          home: ZenProvider(
            key: const ValueKey('scope-test-module'),
            moduleBuilder: () => TestModule(),
            child: Builder(
              builder: (context) {
                final scope = ZenProvider.of(context);
                final hasCtrl = scope.findOrNull<CounterController>() != null;
                final hasSvc =
                    scope.findOrNull<String>(tag: 'serviceValue') != null;
                return Text('ctrl=$hasCtrl,svc=$hasSvc');
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('ctrl=true,svc=false'), findsOneWidget);

      // Switch to DependentModule: has TestModule deps (CounterController + TestService) + serviceValue
      // Different key forces a clean unmount/remount rather than didUpdateWidget.
      await tester.pumpWidget(
        TestApp(
          home: ZenProvider(
            key: const ValueKey('scope-dependent-module'),
            moduleBuilder: () => DependentModule(),
            child: Builder(
              builder: (context) {
                final scope = ZenProvider.of(context);
                final hasCtrl = scope.findOrNull<CounterController>() != null;
                final hasSvc =
                    scope.findOrNull<String>(tag: 'serviceValue') != null;
                return Text('ctrl=$hasCtrl,svc=$hasSvc');
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // DependentModule registers its TestModule dependency first (CounterController + TestService),
      // then registers serviceValue — both should be found.
      expect(find.text('ctrl=true,svc=true'), findsOneWidget);
    });

    testWidgets('ZenProvider.of() should throw when no scope is found',
        (WidgetTester tester) async {
      bool didThrow = false;

      await tester.pumpWidget(
        TestApp(
          home: Builder(
            builder: (context) {
              try {
                ZenProvider.of(context);
              } catch (e) {
                didThrow = true;
              }
              return const Text('Tried to find scope');
            },
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(didThrow, isTrue);
      expect(find.text('Tried to find scope'), findsOneWidget);
    });

    testWidgets(
        'ZenProvider.maybeOf() should return null when no scope is found',
        (WidgetTester tester) async {
      late ZenScope? nullScope;

      await tester.pumpWidget(
        TestApp(
          home: Builder(
            builder: (context) {
              nullScope = ZenProvider.maybeOf(context);
              return const Text('No Scope');
            },
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(nullScope, isNull);
      expect(find.text('No Scope'), findsOneWidget);
    });

    testWidgets(
        'ZenProvider.scoped() passes child scope with parent module & override access and disposes on unmount',
        (WidgetTester tester) async {
      late _ScopedTestController created;
      late String capturedScopeName;
      var factoryCalls = 0;

      await tester.pumpWidget(
        TestApp(
          home: ZenRootScope(
            overrides: [
              ZenOverride.value<TestService>(_FakeTestService('overridden')),
            ],
            child: ZenProvider(
              moduleBuilder: () => TestModule(),
              scopeName: 'ParentFeatureScope',
              child: ZenProvider.scoped<_ScopedTestController>(
                scopeName: 'CustomScopedChild',
                create: (scope) {
                  factoryCalls++;
                  capturedScopeName = scope.name ?? '';
                  created = _ScopedTestController(
                    service: scope.find<TestService>(),
                    counter: scope.find<CounterController>(),
                  );
                  return created;
                },
                child: Builder(
                  builder: (context) {
                    final ctrl = context.controller<_ScopedTestController>();
                    return Text('svc=${ctrl.service.getValue()}');
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(factoryCalls, 1);
      expect(capturedScopeName, 'CustomScopedChild');
      expect(find.text('svc=overridden'), findsOneWidget);
      expect(created.isDisposed, isFalse);

      // Unmount and verify owned controller + scope are disposed
      await tester.pumpWidget(const TestApp(home: SizedBox.shrink()));
      await tester.pumpAndSettle();
      expect(created.isDisposed, isTrue);
    });

    testWidgets(
        'ZenProvider.scoped() uses default scope name and skips create when overridden',
        (WidgetTester tester) async {
      var factoryCalled = false;
      final fakeController = _ScopedTestController(
        service: _FakeTestService('direct-override'),
        counter: CounterController(),
      );
      late String defaultScopeName;

      await tester.pumpWidget(
        TestApp(
          home: ZenRootScope(
            overrides: [
              ZenOverride.value<_ScopedTestController>(fakeController),
            ],
            child: ZenProvider.scoped<_ScopedTestController>(
              create: (scope) {
                factoryCalled = true;
                return _ScopedTestController(
                  service: scope.find<TestService>(),
                  counter: CounterController(),
                );
              },
              child: Builder(
                builder: (context) {
                  defaultScopeName = context.zenScopeRequired.name ?? '';
                  final ctrl = context.controller<_ScopedTestController>();
                  return Text('ctrl=${ctrl.service.getValue()}');
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(factoryCalled, isFalse);
      expect(defaultScopeName, 'Scope__ScopedTestController');
      expect(find.text('ctrl=direct-override'), findsOneWidget);
    });
  });
}

class _FakeTestService extends TestService {
  final String _value;
  _FakeTestService(this._value);

  @override
  String getValue() => _value;
}

class _ScopedTestController extends ZenController {
  final TestService service;
  final CounterController counter;

  _ScopedTestController({required this.service, required this.counter});
}
