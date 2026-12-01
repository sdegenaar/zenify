// test/reactive/rx_tracking_stack_test.dart
// ignore_for_file: deprecated_member_use_from_same_package
import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/reactive/core/rx_tracking.dart';
import 'package:zenify/zenify.dart';
import '../widget_test_helpers.dart';

void main() {
  setUp(() {
    Zen.init();
  });

  tearDown(() {
    Zen.reset();
  });

  group('RxTracking stack & toString safety', () {
    testWidgets(
        'creating an RxComputed inside ZenObserver does not break tracking for subsequent Rx reads',
        (tester) async {
      final first = 1.obs();
      final second = 10.obs();
      final List<RxComputed<int>> createdComputeds = [];

      await tester.pumpWidget(
        TestApp(
          home: ZenObserver(() {
            // Accesses `first` inside a newly constructed RxComputed (pushes/pops inner tracker)
            final doubled = computed(() => first.value * 2);
            createdComputeds.add(doubled);
            // Access `second` AFTER the inner computed finishes — must still be tracked by ZenObserver!
            return Text('doubled=${doubled.value}, second=${second.value}');
          }),
        ),
      );

      expect(find.text('doubled=2, second=10'), findsOneWidget);

      // Mutating `second` must trigger rebuild of the ZenObserver!
      second.value = 25;
      await tester.pump();
      expect(find.text('doubled=2, second=25'), findsOneWidget);

      for (final c in createdComputeds) {
        c.dispose();
      }
      first.dispose();
      second.dispose();
    });

    test(
        'toString() on Rx, RxComputed, and RxFuture does not register tracking',
        () {
      final rx = 42.obs();
      final comp = computed(() => rx.value + 1);
      final fut = RxFuture<String>(Future.value('done'));

      final tracked = <ValueNotifier>[];
      RxTracking.setTracker(tracked.add);
      try {
        expect(rx.toString(), contains('42'));
        expect(comp.toString(), contains('43'));
        expect(fut.toString(), contains('RxFuture'));
      } finally {
        RxTracking.clearTracker();
      }

      expect(tracked, isEmpty);

      fut.dispose();
      comp.dispose();
      rx.dispose();
    });
  });

  group('Rx timing, extensions, RxFuture & RxTransformations hardening', () {
    test(
        'Rx.dispose automatically unregisters timing data and cancels pending timers',
        () async {
      final rx = 0.obs();
      int calls = 0;
      rx.debounce(const Duration(milliseconds: 30), (_) => calls++);
      rx.delay(const Duration(milliseconds: 30), (_) => calls++);
      rx.buffer(const Duration(milliseconds: 30), (_) => calls++);
      rx.throttle(const Duration(milliseconds: 30), (_) => calls++);

      expect(RxTimingUtils.trackedInstanceCount, 1);

      // Trigger timers, then dispose before they fire
      rx.value = 1;
      final callsBeforeDispose = calls; // throttle fires synchronously once
      rx.dispose();

      expect(RxTimingUtils.trackedInstanceCount, 0);
      await Future.delayed(const Duration(milliseconds: 60));
      expect(calls, callsBeforeDispose);
    });

    test('RxInterval start ticks and stops cleanly', () async {
      final interval = RxInterval(const Duration(milliseconds: 10));
      interval.start();
      await Future.delayed(const Duration(milliseconds: 35));
      interval.stop();
      expect(interval.value, greaterThanOrEqualTo(2));
      interval.dispose();
    });

    test(
        'RxMapExtensions.tryRemoveKey removes keys mapped to null and notifies',
        () {
      final map = Rx<Map<String, int?>>({'a': null, 'b': 2});
      int notifications = 0;
      map.addListener(() => notifications++);

      final res = map.tryRemoveKey('a');
      expect(res.isSuccess, isTrue);
      expect(res.value, isNull);
      expect(map.containsKey('a'), isFalse);
      expect(notifications, 1);

      map.dispose();
    });

    testWidgets('RxBoolExtensions isTrue and isFalse track reactively',
        (tester) async {
      final flag = false.obs();

      await tester.pumpWidget(
        TestApp(
          home: ZenObserver(
            () => Text('true=${flag.isTrue},false=${flag.isFalse}'),
          ),
        ),
      );

      expect(find.text('true=false,false=true'), findsOneWidget);

      flag.setTrue();
      await tester.pump();
      expect(find.text('true=true,false=false'), findsOneWidget);

      flag.dispose();
    });

    test(
        'RxFuture guards resolution after disposal and detaches mapped listener',
        () async {
      final completer = Completer<int>();
      final rxFuture = RxFuture<int>(completer.future);
      final mapped = rxFuture.map((n) => n * 2);

      // Disposing mapped detaches listener from source
      mapped.dispose();
      expect(mapped.isDisposed, isTrue);

      // Disposing source before completer finishes should not throw
      rxFuture.dispose();
      expect(rxFuture.isDisposed, isTrue);

      completer.complete(7);
      await Future.delayed(Duration.zero);

      // Error after disposal should also be ignored safely
      final errCompleter = Completer<int>();
      final errFuture = RxFuture<int>(errCompleter.future);
      errFuture.dispose();
      errCompleter.completeError(Exception('late error'));
      await Future.delayed(Duration.zero);
    });

    test('switchMap disposes inner computed on switch and on outer dispose',
        () {
      final selector = 0.obs();
      final a = 10.obs();
      final b = 20.obs();
      final created = <RxComputed<int>>[];

      final switched = selector.switchMap((idx) {
        final c = idx == 0 ? computed(() => a.value) : computed(() => b.value);
        created.add(c);
        return c;
      });

      expect(switched.value, 10);
      expect(created.length, 1);
      expect(created[0].isDisposed, isFalse);

      // Switching disposes previous inner computed
      selector.value = 1;
      expect(switched.value, 20);
      expect(created.length, 2);
      expect(created[0].isDisposed, isTrue);
      expect(created[1].isDisposed, isFalse);

      // Disposing outer disposes active inner computed
      switched.dispose();
      expect(created[1].isDisposed, isTrue);

      selector.dispose();
      a.dispose();
      b.dispose();
    });

    test('whereNotNull retains last non-null value when source emits null', () {
      final source = Rx<int?>(5);
      final nonNull = source.whereNotNull();
      expect(nonNull.value, 5);

      source.value = null;
      expect(nonNull.value, 5);

      source.value = 12;
      expect(nonNull.value, 12);

      nonNull.dispose();
      source.dispose();
    });
  });
}
