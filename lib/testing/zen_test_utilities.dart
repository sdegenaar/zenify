// lib/testing/zen_test_utilities.dart
import 'package:flutter/foundation.dart';
import '../controllers/zen_controller.dart';
import '../core/zen_container.dart';
import '../core/zen_override.dart';
import '../core/zen_scope.dart';
import '../core/zen_logger.dart';
import '../reactive/core/rx_value.dart';

/// Test utility for tracking changes to Rx values
class RxTester<T> {
  final Rx<T> value;
  final List<T> changes = [];
  late final VoidCallback _listener;

  RxTester(this.value) {
    _listener = () => changes.add(value.value);
    value.addListener(_listener);
  }

  void reset() => changes.clear();

  void dispose() => value.removeListener(_listener);

  bool get hasChanged => changes.isNotEmpty;

  T? get lastValue => changes.isEmpty ? null : changes.last;

  bool expectChanges(List<T> expected) {
    if (changes.length != expected.length) return false;
    for (int i = 0; i < changes.length; i++) {
      if (changes[i] != expected[i]) return false;
    }
    return true;
  }
}

/// Isolated test container for unit, integration, and widget testing.
///
/// Backed by a dedicated [ZenContainer] (with real cache timers disabled), so
/// dependencies, query cache, mutation queue, and active counters are fully
/// isolated from [ZenContainer.global].
class ZenTestContainer {
  final ZenContainer _container;

  ZenTestContainer({
    String? name,
    List<ZenOverride> overrides = const [],
  }) : _container = ZenContainer(
          name: name ?? 'TestContainer',
          rootScopeName: name ?? 'TestScope',
          overrides: overrides,
        ) {
    _container.queryCache.configureForTesting(useRealTimers: false);
    ZenLogger.logDebug(
        'ZenTestContainer created with scope: ${scope.name} (${scope.id})');
  }

  /// The underlying isolated [ZenContainer].
  ZenContainer get container => _container;

  /// Register an existing instance.
  T put<T>(T instance, {String? tag, bool isPermanent = false}) {
    ZenLogger.logDebug('Putting $T instance in test container');
    return scope.put<T>(
      instance,
      tag: tag,
      isPermanent: isPermanent,
    );
  }

  /// Register a lazy factory.
  void putLazy<T>(
    T Function() factory, {
    String? tag,
    bool isPermanent = false,
    bool alwaysNew = false,
  }) {
    scope.putLazy<T>(
      factory,
      tag: tag,
      isPermanent: isPermanent,
      alwaysNew: alwaysNew,
    );

    final behavior = alwaysNew
        ? 'factory (always new)'
        : (isPermanent ? 'permanent' : 'temporary');

    ZenLogger.logDebug('Registered lazy $behavior for $T in test container');
  }

  /// Find a dependency in the test container (throws [ZenDependencyNotFoundException] if missing).
  T find<T>({String? tag}) => scope.find<T>(tag: tag);

  /// Find a dependency in the test container, returning `null` if not found.
  T? findOrNull<T>({String? tag}) => scope.findOrNull<T>(tag: tag);

  /// Alias for [find] — throws [ZenDependencyNotFoundException] if not found.
  T require<T>({String? tag}) => scope.find<T>(tag: tag);

  /// Check if a dependency exists without instantiating lazy factories.
  bool exists<T>({String? tag}) => scope.exists<T>(tag: tag);

  /// Delete a dependency.
  bool delete<T>({String? tag, bool force = false}) =>
      scope.delete<T>(tag: tag, force: force);

  /// Clear all dependencies (including permanent ones).
  void clear() {
    scope.clearAll(force: true);
    ZenLogger.logDebug('Cleared all dependencies from test container');
  }

  /// Get all registered dependencies.
  List<dynamic> getAllDependencies() => scope.getAllDependencies();

  /// Dispose this test container and its underlying [ZenContainer].
  void dispose() {
    ZenLogger.logDebug('Disposing ZenTestContainer');
    _container.dispose();
  }

  /// Get the test root [ZenScope].
  ZenScope get scope => _container.rootScope;

  /// Check if the container is disposed.
  bool get isDisposed => _container.isDisposed;
}

/// Utility functions for testing
class ZenTestUtils {
  /// Create a test environment with optional setup
  static ZenTestContainer createTestEnvironment({
    String? name,
    List<ZenOverride> overrides = const [],
    void Function(ZenTestContainer container)? setup,
  }) {
    final container = ZenTestContainer(name: name, overrides: overrides);
    setup?.call(container);
    return container;
  }

  /// Run a test with a clean Zen environment
  static Future<T> runInTestEnvironment<T>(
    Future<T> Function(ZenTestContainer container) test, {
    String? name,
    List<ZenOverride> overrides = const [],
    void Function(ZenTestContainer container)? setup,
  }) async {
    final container = createTestEnvironment(
      name: name,
      overrides: overrides,
      setup: setup,
    );

    try {
      return await test(container);
    } finally {
      container.dispose();
    }
  }

  /// Wait for all pending reactive updates
  static Future<void> pump() async {
    await Future.delayed(Duration.zero);
  }

  /// Wait for a specific duration (useful for debounce/throttle testing)
  static Future<void> wait(Duration duration) async {
    await Future.delayed(duration);
  }

  /// Create a mock controller for testing
  static T createMockController<T extends ZenController>(
    T Function() factory,
    ZenTestContainer container, {
    String? tag,
  }) {
    final controller = factory();
    container.put<T>(controller, tag: tag);
    return controller;
  }

  /// Verify that a reactive value changes as expected
  static Future<bool> verifyReactiveChanges<T>(
    Rx<T> reactive,
    List<T> expectedChanges,
    Future<void> Function() action,
  ) async {
    final tester = RxTester(reactive);

    try {
      await action();
      await pump();

      return tester.expectChanges(expectedChanges);
    } finally {
      tester.dispose();
    }
  }
}

/// Test-specific controller base class with additional utilities
abstract class ZenTestController extends ZenController {
  /// Track all method calls for verification
  final List<String> methodCalls = [];

  /// Track method call with name
  void trackCall(String methodName) {
    methodCalls.add(methodName);
  }

  /// Clear method call history
  void clearCallHistory() {
    methodCalls.clear();
  }

  /// Verify method was called
  bool wasMethodCalled(String methodName) {
    return methodCalls.contains(methodName);
  }

  /// Get call count for method
  int getCallCount(String methodName) {
    return methodCalls.where((call) => call == methodName).length;
  }
}
