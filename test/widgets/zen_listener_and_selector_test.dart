// test/widgets/zen_listener_and_selector_test.dart
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';
import '../widget_test_helpers.dart';

class _Profile {
  final String name;
  final int age;
  final List<String> tags;
  const _Profile(this.name, this.age, [this.tags = const []]);
}

void main() {
  group('ZenListener', () {
    testWidgets('fires listener without rebuilding child', (tester) async {
      final rx = 0.obs();
      var childBuilds = 0;
      final received = <int>[];

      await tester.pumpWidget(
        TestApp(
          home: ZenListener<int>(
            listen: rx,
            listener: (context, value) => received.add(value),
            child: Builder(
              builder: (_) {
                childBuilds++;
                return const Text('static-child');
              },
            ),
          ),
        ),
      );

      expect(childBuilds, 1);
      expect(received, isEmpty);

      rx.value = 1;
      rx.value = 2;
      await tester.pump();

      expect(received, [1, 2]);
      expect(childBuilds, 1);

      rx.dispose();
    });

    testWidgets('respects listenWhen and fireImmediately', (tester) async {
      final rx = 10.obs();
      final events = <String>[];

      await tester.pumpWidget(
        TestApp(
          home: ZenListener<int>(
            listen: rx,
            fireImmediately: true,
            listenWhen: (prev, curr) => curr > prev,
            listener: (_, value) => events.add('v:$value'),
            child: const SizedBox.shrink(),
          ),
        ),
      );

      // Post-frame fireImmediately
      await tester.pump();
      expect(events, ['v:10']);

      rx.value = 5; // decreasing -> skipped
      rx.value = 12; // increasing -> fired
      rx.value = 8; // decreasing -> skipped
      rx.value = 20; // increasing -> fired
      await tester.pump();

      expect(events, ['v:10', 'v:12', 'v:20']);

      rx.dispose();
    });

    testWidgets('didUpdateWidget swaps listenable and dispose detaches',
        (tester) async {
      final rx1 = 'a'.obs();
      final rx2 = 'x'.obs();
      final seen = <String>[];

      await tester.pumpWidget(
        TestApp(
          home: ZenListener<String>(
            listen: rx1,
            listener: (_, v) => seen.add(v),
            child: const SizedBox.shrink(),
          ),
        ),
      );

      rx1.value = 'b';
      expect(seen, ['b']);

      await tester.pumpWidget(
        TestApp(
          home: ZenListener<String>(
            listen: rx2,
            listener: (_, v) => seen.add(v),
            child: const SizedBox.shrink(),
          ),
        ),
      );

      rx1.value = 'c'; // detached
      rx2.value = 'y'; // attached
      expect(seen, ['b', 'y']);

      // Unmount detaches rx2
      await tester.pumpWidget(const SizedBox.shrink());
      rx2.value = 'z';
      expect(seen, ['b', 'y']);

      rx1.dispose();
      rx2.dispose();
    });
  });

  group('ZenSelector', () {
    testWidgets('rebuilds only when selected slice changes', (tester) async {
      final profile = const _Profile('Ada', 30).obs();
      var builds = 0;

      await tester.pumpWidget(
        TestApp(
          home: ZenSelector<_Profile, String>(
            rx: profile,
            selector: (p) => p.name,
            builder: (_, name) {
              builds++;
              return Text('name:$name');
            },
          ),
        ),
      );

      expect(find.text('name:Ada'), findsOneWidget);
      expect(builds, 1);

      // Unrelated field change -> NO rebuild
      profile.value = const _Profile('Ada', 31);
      await tester.pump();
      expect(builds, 1);

      // Selected slice changes -> rebuilds
      profile.value = const _Profile('Grace', 31);
      await tester.pump();
      expect(find.text('name:Grace'), findsOneWidget);
      expect(builds, 2);

      profile.dispose();
    });

    testWidgets('supports custom equals and didUpdateWidget swapping rx',
        (tester) async {
      final p1 = const _Profile('Ada', 30, ['a', 'b']).obs();
      final p2 = const _Profile('Linus', 40, ['c']).obs();
      var builds = 0;

      await tester.pumpWidget(
        TestApp(
          home: ZenSelector<_Profile, List<String>>(
            rx: p1,
            selector: (p) => p.tags,
            equals: (prev, curr) =>
                prev.length == curr.length &&
                prev.indexed.every((e) => curr[e.$1] == e.$2),
            builder: (_, tags) {
              builds++;
              return Text(tags.join(','));
            },
          ),
        ),
      );

      expect(find.text('a,b'), findsOneWidget);
      expect(builds, 1);

      // Different list instance with identical elements -> no rebuild
      p1.value = const _Profile('Ada', 31, ['a', 'b']);
      await tester.pump();
      expect(builds, 1);

      // Actual tag change -> rebuilds
      p1.value = const _Profile('Ada', 31, ['a', 'b', 'c']);
      await tester.pump();
      expect(find.text('a,b,c'), findsOneWidget);
      expect(builds, 2);

      // Swap rx source via didUpdateWidget
      await tester.pumpWidget(
        TestApp(
          home: ZenSelector<_Profile, List<String>>(
            rx: p2,
            selector: (p) => p.tags,
            equals: (prev, curr) =>
                prev.length == curr.length &&
                prev.indexed.every((e) => curr[e.$1] == e.$2),
            builder: (_, tags) {
              builds++;
              return Text(tags.join(','));
            },
          ),
        ),
      );

      expect(find.text('c'), findsOneWidget);
      final buildsAfterSwap = builds;

      // Old rx no longer triggers rebuilds
      p1.value = const _Profile('Ignored', 99, ['z']);
      await tester.pump();
      expect(builds, buildsAfterSwap);

      // New rx triggers rebuild
      p2.value = const _Profile('Linus', 40, ['c', 'd']);
      await tester.pump();
      expect(find.text('c,d'), findsOneWidget);
      expect(builds, buildsAfterSwap + 1);

      await tester.pumpWidget(const SizedBox.shrink());
      p1.dispose();
      p2.dispose();
    });
  });

  group('ZenMultiListener & optional ZenListener.child', () {
    testWidgets('ZenListener without child renders SizedBox.shrink and fires',
        (tester) async {
      final count = 0.obs();
      final seen = <int>[];

      await tester.pumpWidget(
        TestApp(
          home: Column(
            children: [
              ZenListener<int>(
                listen: count,
                listener: (_, v) => seen.add(v),
              ),
              const Text('Sibling'),
            ],
          ),
        ),
      );

      expect(find.text('Sibling'), findsOneWidget);
      count.value = 1;
      count.value = 2;
      await tester.pump();
      expect(seen, [1, 2]);
      count.dispose();
    });

    testWidgets(
        'ZenMultiListener composes heterogeneous listeners with zero child rebuilds and clean disposal',
        (tester) async {
      final err = RxnString(null);
      final count = 0.obs();
      final saved = false.obs();
      final events = <String>[];
      var childBuilds = 0;

      await tester.pumpWidget(
        TestApp(
          home: ZenMultiListener(
            listeners: [
              ZenListener<String?>(
                listen: err,
                listenWhen: (prev, curr) => curr != null && curr != prev,
                listener: (_, msg) => events.add('err:$msg'),
              ),
              ZenListener<int>(
                listen: count,
                fireImmediately: true,
                listener: (_, v) => events.add('count:$v'),
              ),
              ZenListener<bool>(
                listen: saved,
                listenWhen: (_, v) => v,
                listener: (_, __) => events.add('saved'),
              ),
            ],
            child: Builder(
              builder: (_) {
                childBuilds++;
                return const Text('MultiBody');
              },
            ),
          ),
        ),
      );

      await tester.pump();
      expect(find.text('MultiBody'), findsOneWidget);
      expect(events, ['count:0']);
      expect(childBuilds, 1);

      err.value = 'network';
      count.value = 5;
      saved.value = true;
      await tester.pump();

      expect(events, ['count:0', 'err:network', 'count:5', 'saved']);
      expect(childBuilds, 1);

      // Empty listeners list renders child directly
      await tester.pumpWidget(
        const TestApp(
          home: ZenMultiListener(
            listeners: [],
            child: Text('EmptyListeners'),
          ),
        ),
      );
      expect(find.text('EmptyListeners'), findsOneWidget);

      // Previous listeners were disposed on unmount
      err.value = 'ignored';
      count.value = 99;
      await tester.pump();
      expect(events, ['count:0', 'err:network', 'count:5', 'saved']);

      err.dispose();
      count.dispose();
      saved.dispose();
    });

    testWidgets(
        'ZenMultiListener asserts if an inner ZenListener specifies its own child',
        (tester) async {
      final count = 0.obs();
      await tester.pumpWidget(
        TestApp(
          home: ZenMultiListener(
            listeners: [
              ZenListener<int>(
                listen: count,
                listener: (_, __) {},
                child: const Text('AccidentalInnerChild'),
              ),
            ],
            child: const Text('OuterChild'),
          ),
        ),
      );
      expect(tester.takeException(), isA<AssertionError>());
      count.dispose();
    });
  });
}
