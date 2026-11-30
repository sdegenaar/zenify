// test/reactive/rx_batch_and_lazy_computed_test.dart
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/reactive/core/rx_tracking.dart';
import 'package:zenify/zenify.dart';
import '../widget_test_helpers.dart';

void main() {
  setUp(() {
    Zen.reset();
  });

  tearDown(Zen.reset);

  group('Rx.batch()', () {
    test(
        'coalesces multiple writes into a single notification and returns value',
        () {
      final a = 1.obs();
      final b = 2.obs();
      var aNotifies = 0;
      var bNotifies = 0;
      a.addListener(() => aNotifies++);
      b.addListener(() => bNotifies++);

      expect(Rx.isBatching, false);
      final result = Rx.batch(() {
        expect(Rx.isBatching, true);
        a.value = 10;
        a.value = 20;
        a.value = 30;
        b.value = 40;
        // Reads inside batch see updated values immediately
        expect(a.value, 30);
        expect(b.value, 40);
        return a.value + b.value;
      });

      expect(result, 70);
      expect(aNotifies, 1);
      expect(bNotifies, 1);
      a.dispose();
      b.dispose();
    });

    test('supports nested batches and flushes only on outermost exit', () {
      final count = 0.obs();
      var notifies = 0;
      count.addListener(() => notifies++);

      Rx.batch(() {
        count.value = 1;
        Rx.batch(() {
          count.value = 2;
          expect(notifies, 0);
        });
        expect(notifies, 0);
        count.value = 3;
      });

      expect(notifies, 1);
      expect(count.value, 3);
      count.dispose();
    });

    test(
        'suppresses round-trip no-op writes inside batch unless refresh() called',
        () {
      final count = 1.obs();
      var notifies = 0;
      count.addListener(() => notifies++);

      Rx.batch(() {
        count.value = 2;
        count.value = 1; // reverted to baseline
      });
      expect(notifies, 0);

      Rx.batch(() {
        count.refresh();
      });
      expect(notifies, 1);
      count.dispose();
    });

    testWidgets('coalesces multi-Rx updates into a single ZenObserver rebuild',
        (tester) async {
      final first = 'Ada'.obs();
      final last = 'Byron'.obs();
      var builds = 0;

      await tester.pumpWidget(
        TestApp(
          home: ZenObserver(() {
            builds++;
            return Text('${first.value} ${last.value}');
          }),
        ),
      );
      expect(builds, 1);
      expect(find.text('Ada Byron'), findsOneWidget);

      Rx.batch(() {
        first.value = 'Grace';
        last.value = 'Hopper';
      });
      await tester.pump();

      expect(builds, 2);
      expect(find.text('Grace Hopper'), findsOneWidget);

      first.dispose();
      last.dispose();
    });
  });

  group('Lazy & glitch-free RxComputed', () {
    test('unread computed with no listeners skips recomputation until accessed',
        () {
      final n = 1.obs();
      var evaluations = 0;
      final doubled = computed(() {
        evaluations++;
        return n.value * 2;
      });

      expect(evaluations, 1); // initial value

      // 3 writes while nobody is listening or reading -> 0 recomputations!
      n.value = 2;
      n.value = 3;
      n.value = 4;
      expect(evaluations, 1);

      // Reading .value pulls once
      expect(doubled.value, 8);
      expect(evaluations, 2);

      // Reading again without changes does not recompute
      expect(doubled.value, 8);
      expect(evaluations, 2);

      doubled.dispose();
      n.dispose();
    });

    test('diamond dependency graph recomputes glitch-free exactly once', () {
      final a = 1.obs();
      final b = computed(() => a.value * 2);
      final c = computed(() => a.value * 3);

      var dEvaluations = 0;
      final seenValues = <int>[];
      final d = computed(() {
        dEvaluations++;
        return b.value + c.value;
      });

      d.addListener(() => seenValues.add(d.value));
      expect(d.value, 5);
      expect(dEvaluations, 1);

      // Single write to root `a` updates both `b` and `c` -> `d` evaluates ONCE
      a.value = 2;
      expect(d.value, 10);
      expect(dEvaluations, 2);
      expect(seenValues, [10]); // never saw glitch value 7 or 8!

      // Also verify when intermediate node `b` ALSO has an external listener
      final bSeen = <int>[];
      b.addListener(() => bSeen.add(b.value));
      a.value = 3;
      expect(d.value, 15);
      expect(dEvaluations, 3);
      expect(bSeen, [6]);
      expect(seenValues, [10, 15]);

      d.dispose();
      c.dispose();
      b.dispose();
      a.dispose();
    });

    test('Rx.batch() evaluates multi-dependency computed once at batch end',
        () {
      final first = 'Ada'.obs();
      final last = 'Lovelace'.obs();
      var evaluations = 0;
      final full = computed(() {
        evaluations++;
        return '${first.value} ${last.value}';
      });

      final observed = <String>[];
      full.addListener(() => observed.add(full.value));
      expect(evaluations, 1);

      Rx.batch(() {
        first.value = 'Grace';
        last.value = 'Hopper';
      });

      expect(evaluations, 2);
      expect(observed, ['Grace Hopper']);

      full.dispose();
      first.dispose();
      last.dispose();
    });

    test('addListener on dirty unread computed syncs baseline before listening',
        () {
      final a = 1.obs();
      final doubled = computed(() => a.value * 2); // initial = 2

      a.value = 5; // stays dirty (unread, no listeners)

      var notifies = 0;
      doubled.addListener(() => notifies++); // syncs baseline to 10

      // Reverting back to 1 changes derived value 10 -> 2, MUST notify!
      a.value = 1;
      expect(notifies, 1);
      expect(doubled.value, 2);

      doubled.dispose();
      a.dispose();
    });

    test('dynamic branch switching unsubscribes stale dependencies', () {
      final useA = true.obs();
      final a = 10.obs();
      final b = 20.obs();
      var evaluations = 0;

      final selected = computed(() {
        evaluations++;
        return useA.value ? a.value : b.value;
      });
      selected.addListener(() {});
      expect(selected.value, 10);
      expect(evaluations, 1);

      // Switch to branch B
      useA.value = false;
      expect(selected.value, 20);
      expect(evaluations, 2);

      // Updating `a` should no longer trigger recomputation
      a.value = 99;
      expect(evaluations, 2);

      // Updating `b` triggers recomputation
      b.value = 30;
      expect(selected.value, 30);
      expect(evaluations, 3);

      selected.dispose();
      useA.dispose();
      a.dispose();
      b.dispose();
    });

    test('works with plain ValueNotifier dependencies and propagates refresh()',
        () {
      final plain = ValueNotifier<int>(1);
      var extMultiplier = 2;

      final base = computed(() {
        RxTracking.track(plain);
        return plain.value * extMultiplier;
      });
      final chained = computed(() => base.value + 1);
      var chainedNotifies = 0;
      chained.addListener(() => chainedNotifies++);

      expect(chained.value, 3);

      plain.value = 3;
      expect(chained.value, 7);
      expect(chainedNotifies, 1);

      // Changing external non-Rx variable and calling base.refresh() propagates
      extMultiplier = 10;
      base.refresh();
      expect(chained.value, 31);
      expect(chainedNotifies, 2);

      // lastError getter recomputes lazily
      final failFlag = false.obs();
      final flaky = computed<int>(() {
        if (failFlag.value) throw StateError('lazy boom');
        return 1;
      });
      failFlag.value = true;
      expect(flaky.lastError, isNotNull);

      flaky.dispose();
      failFlag.dispose();
      chained.dispose();
      base.dispose();
      plain.dispose();
    });

    test('disposed Rx and RxComputed safely ignore late calls', () {
      final a = 1.obs();
      final c = computed(() => a.value * 2);
      var manualNotifies = 0;
      c.addListener(() => manualNotifies++);
      c.notifyListeners();
      expect(manualNotifies, 1);

      a.dispose();
      a.addComputedListener(() {});
      a.notifyListeners();

      c.dispose();
      c.notifyListeners();
      expect(c.isDisposed, true);
    });
  });
}
