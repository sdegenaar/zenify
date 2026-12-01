// ignore_for_file: deprecated_member_use_from_same_package
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';
import 'package:zenify/di/zen_lifecycle.dart';

/// Tests for deprecated ZenSubscription and di/zen_lifecycle.dart
void main() {
  setUp(Zen.init);
  tearDown(Zen.reset);

  // ══════════════════════════════════════════════════════════
  // ZenSubscription (deprecated in v2.6.0, removed in v3.0.0)
  // ══════════════════════════════════════════════════════════
  group('ZenSubscription', () {
    test('close() marks subscription as disposed and runs callback once', () {
      var disposeCount = 0;
      final sub = ZenSubscription(() => disposeCount++);
      expect(sub.isDisposed, false);
      sub.close();
      expect(sub.isDisposed, true);
      expect(disposeCount, 1);

      // Idempotent
      sub.close();
      expect(disposeCount, 1);
    });

    test('dispose() is alias for close()', () {
      var disposed = false;
      final sub = ZenSubscription(() => disposed = true);
      sub.dispose();
      expect(sub.isDisposed, true);
      expect(disposed, true);
    });
  });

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

    test('catches onInit errors gracefully', () {
      final ctrl = _ThrowingCtrl();
      expect(
        () => ZenLifecycleManager.instance.initializeController(ctrl),
        returnsNormally,
      );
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
