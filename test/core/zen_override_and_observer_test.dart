// test/core/zen_override_and_observer_test.dart
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';

abstract class _Api {
  String fetch();
}

class _ProdApi implements _Api {
  @override
  String fetch() => 'prod';
}

class _FakeApi implements _Api {
  final String tagLabel;
  _FakeApi([this.tagLabel = 'fake']);
  @override
  String fetch() => tagLabel;
}

class _TrackedService extends ZenService {
  final String name;
  bool wasDisposed = false;
  _TrackedService(this.name);

  @override
  void onClose() {
    wasDisposed = true;
    super.onClose();
  }
}

class _NoOpObserver extends ZenContainerObserver {
  const _NoOpObserver();
}

class _RecordingObserver extends ZenContainerObserver {
  final List<String> events = [];

  @override
  void onScopeCreated(ZenScope scope) => events.add('scope+:${scope.name}');

  @override
  void onScopeDisposed(ZenScope scope) => events.add('scope-:${scope.name}');

  @override
  void onDependencyRegistered(
    ZenScope scope,
    Type type,
    Object? instance, {
    String? tag,
  }) {
    events.add('dep+:$type${tag != null ? ':$tag' : ''}');
  }

  @override
  void onDependencyDeleted(
    ZenScope scope,
    Type type, {
    String? tag,
  }) {
    events.add('dep-:$type${tag != null ? ':$tag' : ''}');
  }

  @override
  void onQueryError(ZenQuery query, Object error, StackTrace stackTrace) {
    events.add('queryErr:${query.queryKey}:$error');
  }

  @override
  void onStreamQueryError(
    ZenStreamQuery query,
    Object error,
    StackTrace stackTrace,
  ) {
    events.add('streamErr:${query.queryKey}:$error');
  }

  @override
  void onMutationError(
    ZenMutation mutation,
    Object error,
    StackTrace stackTrace,
  ) {
    events.add('mutErr:${mutation.mutationKey}:$error');
  }
}

class _ThrowingObserver extends ZenContainerObserver {
  @override
  void onScopeCreated(ZenScope scope) => throw StateError('boom scope+');

  @override
  void onScopeDisposed(ZenScope scope) => throw StateError('boom scope-');

  @override
  void onDependencyRegistered(
    ZenScope scope,
    Type type,
    Object? instance, {
    String? tag,
  }) =>
      throw StateError('boom dep+');

  @override
  void onDependencyDeleted(ZenScope scope, Type type, {String? tag}) =>
      throw StateError('boom dep-');

  @override
  void onQueryError(ZenQuery query, Object error, StackTrace stackTrace) =>
      throw StateError('boom queryErr');

  @override
  void onStreamQueryError(
    ZenStreamQuery query,
    Object error,
    StackTrace stackTrace,
  ) =>
      throw StateError('boom streamErr');

  @override
  void onMutationError(
    ZenMutation mutation,
    Object error,
    StackTrace stackTrace,
  ) =>
      throw StateError('boom mutErr');
}

void main() {
  setUp(() {
    Zen.reset();
    ZenConfig.logLevel = ZenLogLevel.none;
  });

  tearDown(() {
    Zen.reset();
  });

  group('ZenOverride', () {
    test('ZenOverride.value intercepts root, child, and standalone put/putLazy',
        () {
      final fakeApi = _FakeApi('override-api');
      final taggedFake = _FakeApi('override-tagged');
      final sharedService = _TrackedService('shared-override');

      final valueOverride = ZenOverride.value<_Api>(fakeApi);
      expect(valueOverride.targetType, _Api);
      expect(valueOverride.overrideKey, '_Api');

      final taggedOverride = ZenOverride.value<_Api>(
        taggedFake,
        tag: 'v2',
        isPermanent: true,
      );
      expect(taggedOverride.overrideKey, '_Api:v2');

      final container = ZenContainer(
        name: 'OverrideContainer',
        overrides: [
          valueOverride,
          taggedOverride,
          ZenOverride.value<_TrackedService>(sharedService),
        ],
      );

      expect(container.hasOverrides, true);
      expect(container.hasOverride<_Api>(), true);
      expect(container.hasOverride<_Api>(tag: 'v2'), true);
      expect(container.hasOverride<int>(), false);
      expect(container.findOverride<_Api>(), same(valueOverride));
      expect(container.findOverride<int>(), isNull);

      // Production registration on rootScope is intercepted
      final putResult = container.put<_Api>(_ProdApi());
      expect(putResult, same(fakeApi));
      expect(container.find<_Api>().fetch(), 'override-api');

      // putLazy on rootScope is intercepted too
      container.putLazy<_Api>(() => _ProdApi(), tag: 'v2');
      expect(container.find<_Api>(tag: 'v2').fetch(), 'override-tagged');

      // Child scope put/putLazy uses shared root override & disposing child
      // does NOT dispose the shared root override service
      final child = container.createScope(name: 'Child');
      final childSvc = child.put<_TrackedService>(_TrackedService('real'));
      expect(childSvc, same(sharedService));
      child.putLazy<_Api>(() => _ProdApi());
      expect(child.find<_Api>(), same(fakeApi));

      child.dispose();
      expect(sharedService.wasDisposed, false);

      // Standalone scope (parent == null) in same container exercises direct
      // resolvePut & resolvePutLazy fallback paths
      final standalone1 = ZenScope(name: 'Standalone1', container: container);
      final standalonePut = standalone1.put<_Api>(_ProdApi());
      expect(standalonePut, same(fakeApi));

      final standalone2 = ZenScope(name: 'Standalone2', container: container);
      standalone2.putLazy<_Api>(() => _ProdApi());
      expect(standalone2.find<_Api>(), same(fakeApi));

      standalone1.dispose();
      standalone2.dispose();
      container.dispose();
      expect(sharedService.wasDisposed, true);
    });

    test('ZenOverride.lazy supports singleton, alwaysNew, tagged & standalone',
        () {
      var singletonCalls = 0;
      var alwaysNewCalls = 0;

      final container = ZenContainer(
        name: 'LazyOverride',
        overrides: [
          ZenOverride.lazy<_Api>(() {
            singletonCalls++;
            return _FakeApi('lazy-singleton-$singletonCalls');
          }),
          ZenOverride.lazy<_Api>(
            () {
              alwaysNewCalls++;
              return _FakeApi('lazy-new-$alwaysNewCalls');
            },
            tag: 'fresh',
            alwaysNew: true,
          ),
        ],
      );

      // Not invoked until first lookup
      expect(singletonCalls, 0);
      expect(alwaysNewCalls, 0);

      // Production put intercepted by lazy override
      final resolved = container.put<_Api>(_ProdApi());
      expect(resolved.fetch(), 'lazy-singleton-1');
      expect(singletonCalls, 1);

      // Second lookup reuses singleton
      expect(container.find<_Api>().fetch(), 'lazy-singleton-1');
      expect(singletonCalls, 1);

      // alwaysNew creates a fresh instance each time
      final f1 = container.find<_Api>(tag: 'fresh');
      final f2 = container.find<_Api>(tag: 'fresh');
      expect(f1.fetch(), 'lazy-new-1');
      expect(f2.fetch(), 'lazy-new-2');
      expect(alwaysNewCalls, 2);

      // Child scope putLazy intercepted without duplicating
      final child = container.createScope(name: 'Child');
      child.putLazy<_Api>(() => _ProdApi());
      expect(child.find<_Api>().fetch(), 'lazy-singleton-1');

      // Standalone scopes exercise lazy resolvePut & resolvePutLazy fallback
      final standalone1 = ZenScope(name: 'S1', container: container);
      final s1Val = standalone1.put<_Api>(_ProdApi());
      expect(s1Val.fetch(), 'lazy-singleton-2');

      final standalone2 = ZenScope(name: 'S2', container: container);
      standalone2.putLazy<_Api>(() => _ProdApi());
      expect(standalone2.find<_Api>().fetch(), 'lazy-singleton-3');

      standalone1.dispose();
      standalone2.dispose();
      child.dispose();
      container.dispose();
    });

    test('container without overrides fast-paths hasOverride/findOverride', () {
      final container = ZenContainer(name: 'NoOverrides');
      expect(container.hasOverrides, false);
      expect(container.hasOverride<_Api>(), false);
      expect(container.findOverride<_Api>(), isNull);
      expect(container.unusedOverrides, isEmpty);
      container.dispose();
    });

    test(
        'tracks unusedOverrides and warns on concrete-subtype registration mismatch',
        () {
      final usedOverride = ZenOverride.value<_Api>(_FakeApi('used'));
      final taggedUnused =
          ZenOverride.value<_Api>(_FakeApi('tagged'), tag: 'v2');
      final unusedOverride = ZenOverride.value<int>(99);

      final container = ZenContainer(
        name: 'OverrideDiagnostics',
        overrides: [usedOverride, taggedUnused, unusedOverride],
      );

      // Initially all 3 overrides are unused
      expect(
        container.unusedOverrides,
        containsAll([usedOverride, taggedUnused, unusedOverride]),
      );

      // Registering concrete subtype _ProdApi instead of _Api triggers debug
      // supertype-mismatch warning (both eager put and lazy putLazy)
      final child = container.createScope(name: 'MismatchScope');
      child.put(_ProdApi());
      child.putLazy(() => _ProdApi(), tag: 'v2');
      child.find<_ProdApi>(tag: 'v2');

      // Reading via find<_Api>() consumes usedOverride
      expect(container.find<_Api>().fetch(), 'used');
      expect(container.unusedOverrides, isNot(contains(usedOverride)));
      expect(container.unusedOverrides,
          containsAll([taggedUnused, unusedOverride]));

      // Intercepting putLazy consumes taggedUnused
      child.putLazy<_Api>(() => _ProdApi(), tag: 'v2');
      expect(container.unusedOverrides, [unusedOverride]);

      // Reset clears consumption state while preserving overrides
      container.reset();
      expect(container.unusedOverrides.length, 3);
      expect(container.overrides.length, 3);

      container.dispose();
    });

    test(
        'ZenOverride.scoped resolves sibling deps in root & child scopes, disposes child overrides, and validates flags',
        () {
      expect(
        () => ZenOverride.lazy<String>(
          () => 'invalid',
          isPermanent: true,
          alwaysNew: true,
        ),
        throwsArgumentError,
      );
      expect(
        () => ZenOverride.scoped<String>(
          (_) => 'invalid',
          isPermanent: true,
          alwaysNew: true,
        ),
        throwsArgumentError,
      );

      var rootFactoryCalls = 0;
      var childFactoryCalls = 0;
      final disposedChildren = <String>[];

      final scopedRoot = ZenOverride.scoped<String>(
        (scope) {
          rootFactoryCalls++;
          return 'root:${scope.find<int>(tag: 'seed')}';
        },
        tag: 'derived',
      );
      final scopedChild = ZenOverride.scoped<_DisposableChildCtrl>(
        (scope) {
          childFactoryCalls++;
          final localRepo = scope.find<String>(tag: 'localRepo');
          return _DisposableChildCtrl(
            label: 'fake:$localRepo',
            onDispose: () => disposedChildren.add('fake:$localRepo'),
          );
        },
      );
      final scopedLazyChild = ZenOverride.scoped<String>(
        (scope) => 'lazy:${scope.find<String>(tag: 'localRepo')}',
        tag: 'lazyTag',
        alwaysNew: true,
      );

      final container = ZenContainer(
        name: 'ScopedOverrideApp',
        overrides: [scopedRoot, scopedChild, scopedLazyChild],
      );
      container.put<int>(42, tag: 'seed');

      // Lazy until resolved
      expect(rootFactoryCalls, 0);
      expect(container.overrides, hasLength(3));

      // Root resolution reads sibling root dependency
      expect(container.find<String>(tag: 'derived'), 'root:42');
      expect(rootFactoryCalls, 1);
      // Root put interception reuses existing root binding
      expect(
        container.put<String>('real-ignored', tag: 'derived'),
        'root:42',
      );
      expect(rootFactoryCalls, 1);
      // Root putLazy interception is a no-op when already registered in root
      container.putLazy<String>(() => 'real-lazy', tag: 'derived');

      // Child scope put interception binds to child scope, sees child dep, and auto-disposes
      final childScope = container.createScope(name: 'CheckoutScope');
      childScope.put<String>('cart-repo-1', tag: 'localRepo');
      final resolved = childScope.put<_DisposableChildCtrl>(
        _DisposableChildCtrl(label: 'real', onDispose: () {}),
      );
      expect(resolved.label, 'fake:cart-repo-1');
      expect(childFactoryCalls, 1);

      // Child scope putLazy interception binds lazily to child scope (and alwaysNew works)
      childScope.putLazy<String>(() => 'real-lazy', tag: 'lazyTag');
      expect(childScope.find<String>(tag: 'lazyTag'), 'lazy:cart-repo-1');

      // Disposing child scope disposes the child-bound scoped override!
      childScope.dispose();
      expect(disposedChildren, ['fake:cart-repo-1']);

      container.dispose();
    });
  });

  group('ZenContainerObserver', () {
    test(
        'records scope, DI, query error, infinite query error & mutation error',
        () async {
      const noop = _NoOpObserver();
      final recorder = _RecordingObserver();
      final container = ZenContainer(
        name: 'Observed',
        observers: [noop, recorder],
      );
      container.queryCache.configureForTesting(useRealTimers: false);

      // addObserver adds a new observer and deduplicates existing ones
      final extra = _RecordingObserver();
      container.addObserver(extra);
      container.addObserver(recorder);
      expect(container.observers.length, 3);
      container.removeObserver(extra);
      expect(container.observers.length, 2);

      final child = container.createScope(name: 'ProfileScope');
      child.put<String>('alice', tag: 'user');
      child.delete<String>(tag: 'user');
      child.put<int>(42);
      child.delete<int>();
      child.dispose();

      // Failing query
      final failingQuery = ZenQuery<String>(
        queryKey: 'broken:query',
        container: container,
        fetcher: (_) async => throw Exception('query-boom'),
        config: const ZenQueryConfig(
          retryCount: 0,
          refetchOnMount: RefetchBehavior.never,
        ),
      );
      try {
        await failingQuery.fetch();
      } catch (_) {}

      // Failing infinite query
      final failingInfinite = ZenInfiniteQuery<String>(
        queryKey: 'broken:infinite',
        container: container,
        infiniteFetcher: (_, __) async => throw Exception('infinite-boom'),
        getNextPageParam: (_, __) => null,
        initialPageParam: 1,
        config: const ZenQueryConfig(
          retryCount: 0,
          refetchOnMount: RefetchBehavior.never,
        ),
      );
      try {
        await failingInfinite.fetch();
      } catch (_) {}

      // Failing stream query (stream error + synchronous streamFn throw)
      final sc = StreamController<String>.broadcast();
      final streamErrQuery = ZenStreamQuery<String>(
        queryKey: 'broken:stream',
        container: container,
        streamFn: () => sc.stream,
      );
      sc.addError(Exception('stream-boom'));
      await Future<void>.delayed(Duration.zero);

      final syncFailStream = ZenStreamQuery<String>(
        queryKey: 'broken:streamSync',
        container: container,
        streamFn: () => throw Exception('stream-sync-boom'),
      );

      // Failing mutation
      final failingMut = ZenMutation<String, String>(
        mutationKey: 'broken:mut',
        container: container,
        mutationFn: (_) async => throw Exception('mut-boom'),
      );
      await failingMut.mutate('go');

      expect(recorder.events, contains('scope+:ProfileScope'));
      expect(recorder.events, contains('scope-:ProfileScope'));
      expect(recorder.events, contains('dep+:String:user'));
      expect(recorder.events, contains('dep-:String:user'));
      expect(recorder.events, contains('dep+:int'));
      expect(recorder.events, contains('dep-:int'));
      expect(
        recorder.events.any((e) =>
            e.startsWith('queryErr:broken:query:') && e.contains('query-boom')),
        true,
      );
      expect(
        recorder.events.any((e) =>
            e.startsWith('queryErr:broken:infinite:') &&
            e.contains('infinite-boom')),
        true,
      );
      expect(
        recorder.events.any((e) =>
            e.startsWith('streamErr:broken:stream:') &&
            e.contains('stream-boom')),
        true,
      );
      expect(
        recorder.events.any((e) =>
            e.startsWith('streamErr:broken:streamSync:') &&
            e.contains('stream-sync-boom')),
        true,
      );
      expect(
        recorder.events.any((e) =>
            e.startsWith('mutErr:broken:mut:') && e.contains('mut-boom')),
        true,
      );

      // Remove observer stops further notifications
      container.removeObserver(recorder);
      expect(container.observers.length, 1);
      final countBefore = recorder.events.length;
      container.put<double>(3.14);
      expect(recorder.events.length, countBefore);

      await sc.close();
      streamErrQuery.dispose();
      syncFailStream.dispose();
      failingQuery.dispose();
      failingInfinite.dispose();
      failingMut.dispose();
      container.dispose();
    });

    test('throwing observers never break container, scope, query, or mutation',
        () async {
      final throwing = _ThrowingObserver();
      final recorder = _RecordingObserver();
      final container = ZenContainer(
        name: 'Resilient',
        observers: [throwing, recorder],
      );
      container.queryCache.configureForTesting(useRealTimers: false);

      final child = container.createScope(name: 'SafeScope');
      child.put<String>('ok');
      child.delete<String>();
      child.dispose();

      final q = ZenQuery<String>(
        queryKey: 'q:err',
        container: container,
        fetcher: (_) async => throw Exception('qfail'),
        config: const ZenQueryConfig(
          retryCount: 0,
          refetchOnMount: RefetchBehavior.never,
        ),
      );
      try {
        await q.fetch();
      } catch (_) {}

      final sq = ZenStreamQuery<String>(
        queryKey: 'sq:err',
        container: container,
        streamFn: () => throw Exception('sqfail'),
      );

      final m = ZenMutation<String, String>(
        mutationKey: 'm:err',
        container: container,
        mutationFn: (_) async => throw Exception('mfail'),
      );
      await m.mutate('x');

      // Second observer still received every event despite first throwing
      expect(recorder.events, contains('scope+:SafeScope'));
      expect(recorder.events, contains('scope-:SafeScope'));
      expect(recorder.events, contains('dep+:String'));
      expect(recorder.events, contains('dep-:String'));
      expect(recorder.events.any((e) => e.startsWith('queryErr:q:err:')), true);
      expect(
        recorder.events.any((e) => e.startsWith('streamErr:sq:err:')),
        true,
      );
      expect(recorder.events.any((e) => e.startsWith('mutErr:m:err:')), true);

      sq.dispose();
      q.dispose();
      m.dispose();
      container.dispose();
    });
  });
}

class _DisposableChildCtrl extends ZenController {
  final String label;
  final void Function() onDispose;

  _DisposableChildCtrl({required this.label, required this.onDispose});

  @override
  void onClose() {
    onDispose();
    super.onClose();
  }
}
