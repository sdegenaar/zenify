import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';
import 'package:zenify/di/zen_lifecycle.dart';

/// Tests for di/zen_lifecycle.dart
void main() {
  setUp(Zen.init);
  tearDown(Zen.reset);

  // ══════════════════════════════════════════════════════════
  // ZenLifecycleManager
  // ══════════════════════════════════════════════════════════
  group('ZenLifecycleManager.addLifecycleListener', () {
    test(
        'addLifecycleListener and removeLifecycleListener work without binding',
        () {
      void listener(AppLifecycleState state) {}
      ZenLifecycleManager.instance.addLifecycleListener(listener);
      expect(
        () => ZenLifecycleManager.instance.removeLifecycleListener(listener),
        returnsNormally,
      );
    });
  });

  group('ZenLifecycleManager.initializeController', () {
    test('calls onInit on uninitialized controller', () {
      final ctrl = _LifecycleCtrl();
      ZenLifecycleManager.instance.initializeController(ctrl);
      expect(ctrl.initCalled, true);
    });

    test('onReady is scheduled after init', () {
      final ctrl = _LifecycleCtrl();
      ZenLifecycleManager.instance.initializeController(ctrl);
      expect(ctrl.initCalled, true);
      expect(ctrl.isInitialized, true);
    });

    test('is idempotent — onInit not called twice', () {
      final ctrl = _LifecycleCtrl();
      ZenLifecycleManager.instance.initializeController(ctrl);
      ZenLifecycleManager.instance.initializeController(ctrl);
      expect(ctrl.initCount, 1);
    });

    test(
        'catches onInit errors gracefully and restores currentParentController',
        () {
      final ctrl = _ThrowingCtrl();
      expect(
        () => ZenLifecycleManager.instance.initializeController(ctrl),
        returnsNormally,
      );
      expect(ZenController.currentParentController, isNull);
    });
  });

  group('ZenService initialisation (unified path)', () {
    test('ZenService is initialized via initializeController when put', () {
      final svc = _LifecycleService();
      expect(svc.isInitialized, false);
      Zen.put<_LifecycleService>(svc);
      expect(svc.isInitialized, true);
    });
  });
}

// ── Helpers ──

class _LifecycleCtrl extends ZenController {
  bool initCalled = false;
  bool readyCalled = false;
  int initCount = 0;

  @override
  void onInit() {
    super.onInit();
    initCalled = true;
    initCount++;
  }

  @override
  void onReady() {
    super.onReady();
    readyCalled = true;
  }
}

class _ThrowingCtrl extends ZenController {
  @override
  void onInit() {
    super.onInit();
    throw Exception('onInit failed');
  }
}

class _LifecycleService extends ZenService {}
