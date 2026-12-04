// lib/testing/zen_test_mode.dart
import '../core/zen_container.dart';
import '../core/zen_scope.dart';
import '../core/zen_logger.dart';

/// Test mode utilities for easy mocking and test setup.
///
/// Works on [ZenContainer.global] via `Zen.testMode()` or on any isolated
/// [ZenContainer] via `container.testMode()`.
class ZenTestMode {
  final ZenContainer _container;

  ZenTestMode._(this._container) {
    // Automatically configure cache for testing when test mode is entered
    _container.queryCache.configureForTesting(useRealTimers: false);
    ZenLogger.logDebug(
        '🧪 Test Mode: Query cache configured (timers disabled)');
  }

  static final ZenTestMode _globalInstance = ZenTestMode._(ZenContainer.global);

  /// Get the global test mode instance targeting [ZenContainer.global].
  factory ZenTestMode() {
    ZenContainer.global.queryCache.configureForTesting(useRealTimers: false);
    return _globalInstance;
  }

  /// Create a test mode helper scoped to a specific [ZenContainer].
  factory ZenTestMode.forContainer(ZenContainer container) =>
      ZenTestMode._(container);

  /// Replace a dependency with a mock/fake implementation.
  ZenTestMode mock<T>(T instance, {String? tag}) {
    ZenLogger.logDebug('🧪 Test Mode: Mocking $T${tag != null ? ':$tag' : ''}');

    _container.delete<T>(tag: tag, force: true);
    _container.put<T>(instance, tag: tag);

    return this;
  }

  /// Replace a dependency with a factory function.
  ZenTestMode mockLazy<T>(
    T Function() factory, {
    String? tag,
    bool alwaysNew = false,
  }) {
    ZenLogger.logDebug(
        '🧪 Test Mode: Mocking $T${tag != null ? ':$tag' : ''} (${alwaysNew ? 'always new' : 'lazy singleton'})');

    _container.delete<T>(tag: tag, force: true);
    _container.putLazy<T>(factory, tag: tag, alwaysNew: alwaysNew);

    return this;
  }

  /// Create an isolated test scope inside this container.
  ZenScope isolatedScope({String? name}) {
    final scopeName =
        name ?? 'TestScope-${DateTime.now().millisecondsSinceEpoch}';
    ZenLogger.logDebug('🧪 Test Mode: Creating isolated scope: $scopeName');

    return _container.createScope(name: scopeName);
  }

  /// Clear this container's query cache.
  ZenTestMode clearQueryCache() {
    _container.queryCache.clear();
    ZenLogger.logDebug('🧪 Test Mode: Query cache cleared');
    return this;
  }

  /// Reset query cache and re-enable real timers.
  void reset() {
    ZenLogger.logDebug('🧪 Test Mode: Reset');
    _container.queryCache.clear();
    _container.queryCache.configureForTesting(useRealTimers: true);
  }
}
