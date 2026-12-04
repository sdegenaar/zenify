// test/di/zen_scope_hardening_test.dart
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';

abstract class _ApiClient {
  String fetch();
}

class _RealApiClient implements _ApiClient {
  @override
  String fetch() => 'real';
}

class _AutoPermanentService extends ZenService {}

class _NamedPlainManager extends ZenService {}

class _LifecycleCountController extends ZenController {
  int pauseCount = 0;
  int resumeCount = 0;

  @override
  void onPause() {
    super.onPause();
    pauseCount++;
  }

  @override
  void onResume() {
    super.onResume();
    resumeCount++;
  }
}

class _NestedParentCtrl extends ZenController {}

class _NestedChildCtrl extends ZenController {}

class _MetricsCtrl extends ZenController {}

class _ThrowingDisposeCtrl extends ZenController {
  @override
  // ignore: must_call_super
  void dispose() {
    throw StateError('dispose boom');
  }
}

void main() {
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await Zen.init(registerDevTools: false);
    ZenConfig.enablePerformanceMetrics = false;
    ZenMetrics.reset();
  });

  tearDown(() {
    ZenConfig.enablePerformanceMetrics = false;
    ZenMetrics.reset();
    Zen.reset();
  });

  group('ZenScope hardening', () {
    test('generates unique monotonic scope IDs even in a tight loop', () {
      final scopes = List.generate(50, (_) => ZenScope(name: 'SameName'));
      final uniqueIds = scopes.map((s) => s.id).toSet();
      expect(uniqueIds.length, 50);
      for (final s in scopes) {
        s.dispose();
      }
    });

    test('exists<T>() does not instantiate lazy or alwaysNew factories', () {
      final scope = Zen.createScope(name: 'LazyCheck');
      final child = scope.createChild(name: 'LazyChild');
      int lazyCalls = 0;
      int factoryCalls = 0;

      scope.putLazy<String>(() {
        lazyCalls++;
        return 'lazy-val';
      });
      scope.putLazy<int>(() {
        factoryCalls++;
        return factoryCalls;
      }, alwaysNew: true, tag: 'req');

      expect(scope.exists<String>(), isTrue);
      expect(child.exists<String>(), isTrue);
      expect(scope.exists<int>(tag: 'req'), isTrue);
      expect(child.exists<int>(tag: 'req'), isTrue);
      expect(scope.exists<double>(), isFalse);

      // Zero factory invocations
      expect(lazyCalls, 0);
      expect(factoryCalls, 0);

      // Now actually resolve
      expect(child.find<String>(), 'lazy-val');
      expect(lazyCalls, 1);

      scope.dispose();
    });

    test('tagged bindings do not collide across different types with same tag',
        () {
      final scope = Zen.createScope(name: 'TagCollision');
      scope.put<String>('hello', tag: 'v1');
      scope.put<int>(42, tag: 'v1');

      expect(scope.find<String>(tag: 'v1'), 'hello');
      expect(scope.find<int>(tag: 'v1'), 42);
      expect(scope.exists<String>(tag: 'v1'), isTrue);
      expect(scope.exists<int>(tag: 'v1'), isTrue);

      // Deleting String with tag 'v1' preserves int with tag 'v1'
      expect(scope.delete<String>(tag: 'v1'), isTrue);
      expect(scope.findOrNull<String>(tag: 'v1'), isNull);
      expect(scope.find<int>(tag: 'v1'), 42);

      // Subtype lookup by interface still works
      final impl = _RealApiClient();
      scope.put<_RealApiClient>(impl, tag: 'sub');
      expect(scope.find<_ApiClient>(tag: 'sub'), same(impl));
      expect(scope.exists<_ApiClient>(tag: 'sub'), isTrue);
      expect(scope.delete<_ApiClient>(tag: 'sub'), isTrue);
      expect(scope.findOrNull<_RealApiClient>(tag: 'sub'), isNull);

      // Permanent subtype registered under concrete type is protected when deleted via interface
      final permImpl = _RealApiClient();
      scope.put<_RealApiClient>(permImpl, tag: 'perm-sub', isPermanent: true);
      expect(scope.delete<_ApiClient>(tag: 'perm-sub'), isFalse);
      expect(scope.delete<_ApiClient>(tag: 'perm-sub', force: true), isTrue);

      // clearAll catches errors from throwing dispose() overrides (untagged and tagged)
      scope.put<_ThrowingDisposeCtrl>(_ThrowingDisposeCtrl());
      scope.put<_ThrowingDisposeCtrl>(_ThrowingDisposeCtrl(), tag: 'bad');
      expect(() => scope.clearAll(force: true), returnsNormally);

      scope.dispose();
      expect(scope.findOwnOfType<ZenController>(), isEmpty);
    });

    test(
        'deleteByTag and clearAll preserve isPermanent on interface-registered tagged deps',
        () {
      final scope = Zen.createScope(name: 'InterfacePerm');
      final client = _RealApiClient();
      scope.put<_ApiClient>(client, tag: 'primary', isPermanent: true);
      scope.put<String>('temp', tag: 'temp-tag', isPermanent: false);

      expect(scope.deleteByTag('primary'), isFalse);
      expect(scope.find<_ApiClient>(tag: 'primary'), same(client));

      scope.clearAll(force: false);
      expect(scope.find<_ApiClient>(tag: 'primary'), same(client));
      expect(scope.findOrNull<String>(tag: 'temp-tag'), isNull);

      expect(scope.deleteByTag('primary', force: true), isTrue);
      expect(scope.findOrNull<_ApiClient>(tag: 'primary'), isNull);

      scope.dispose();
    });

    test(
        'clearAll(force: false) removes only non-permanent factories and keeps permanent factories',
        () {
      final scope = Zen.createScope(name: 'FactoryPerm');
      scope.putLazy<String>(() => 'perm', isPermanent: true);
      scope.putLazy<int>(() => 123, isPermanent: false);
      scope.putLazy<double>(() => 3.14, alwaysNew: true);

      scope.clearAll(force: false);

      expect(scope.exists<String>(), isTrue);
      expect(scope.exists<int>(), isFalse);
      expect(scope.exists<double>(), isFalse);
      expect(scope.find<String>(), 'perm');

      scope.dispose();
    });

    test(
        'scope.put defaults ZenService to permanent=true and allows explicit override',
        () {
      final scope = Zen.createScope(name: 'ServicePerm');
      final permSvc = _AutoPermanentService();
      final tempSvc = _NamedPlainManager();

      scope.put(permSvc);
      scope.put(tempSvc, isPermanent: false);

      expect(scope.isPermanent(type: _AutoPermanentService), isTrue);
      expect(scope.isPermanent(type: _NamedPlainManager), isFalse);

      expect(scope.delete<_AutoPermanentService>(), isFalse);
      expect(scope.delete<_NamedPlainManager>(), isTrue);
      expect(permSvc.isDisposed, isFalse);
      expect(tempSvc.isDisposed, isTrue);

      scope.dispose();
      expect(permSvc.isDisposed, isTrue);
    });
  });

  group('ZenLifecycleManager & ZenDebug active scope visibility', () {
    testWidgets(
        'nested scopes and standalone scopes each receive lifecycle events exactly once',
        (tester) async {
      final rootCtrl = _LifecycleCountController();
      final childCtrl = _LifecycleCountController();
      final grandChildCtrl = _LifecycleCountController();
      final standaloneCtrl = _LifecycleCountController();

      Zen.rootScope.put(rootCtrl);
      final child = Zen.rootScope.createChild(name: 'Child');
      child.put(childCtrl);
      final grandChild = child.createChild(name: 'GrandChild');
      grandChild.put(grandChildCtrl);

      final standalone = ZenScope(name: 'Standalone');
      standalone.put(standaloneCtrl);

      // Standalone scope appears in ZenDebug.allScopes
      expect(ZenDebug.allScopes, contains(standalone));

      // Trigger app lifecycle pause and resume via WidgetsBinding
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

      expect(rootCtrl.pauseCount, 1);
      expect(childCtrl.pauseCount, 1);
      expect(grandChildCtrl.pauseCount, 1);
      expect(standaloneCtrl.pauseCount, 1);

      expect(rootCtrl.resumeCount, 1);
      expect(childCtrl.resumeCount, 1);
      expect(grandChildCtrl.resumeCount, 1);
      expect(standaloneCtrl.resumeCount, 1);

      standalone.dispose();
      expect(ZenDebug.allScopes, isNot(contains(standalone)));
    });
  });

  group('ZenController nested disposal & metrics', () {
    test(
        'early disposal of child restores active parent and handles disposed parent safely',
        () {
      final parent = _NestedParentCtrl();
      final child = _NestedChildCtrl();

      parent.onInit();
      expect(ZenController.currentParentController, same(parent));

      child.onInit();
      expect(ZenController.currentParentController, same(child));

      // Dispose child before onReady -> restores parent
      child.dispose();
      expect(ZenController.currentParentController, same(parent));

      // Now dispose parent -> restores null
      parent.dispose();
      expect(ZenController.currentParentController, isNull);
    });

    test(
        'ZenMetrics tracks controller creation and disposal when metrics enabled',
        () {
      ZenConfig.enablePerformanceMetrics = true;
      final ctrl = _MetricsCtrl();
      ctrl.onInit();
      expect(ZenMetrics.activeControllers, 1);
      expect(ZenMetrics.totalControllersCreated, 1);

      ctrl.dispose();
      expect(ZenMetrics.activeControllers, 0);
      expect(ZenMetrics.totalControllersDisposed, 1);
    });
  });
}
