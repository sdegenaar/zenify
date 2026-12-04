import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';

void main() {
  setUp(Zen.init);
  tearDown(Zen.reset);

  group('RxMap primary operations', () {
    test('[]= sets, tracks, and notifies', () {
      final rx = RxMap<String, int>({'a': 1});
      int notified = 0;
      rx.addListener(() => notified++);
      rx['a'] = 99;
      expect(notified, 1);
      expect(rx['a'], 99);
    });

    test(
        'remove, clear, addAll, addEntries, putIfAbsent, removeWhere, updateAll',
        () {
      final rx = RxMap<String, int>({'a': 1, 'b': 2});
      expect(rx.remove('a'), 1);
      expect(rx.remove('z'), isNull);

      rx.addAll({'c': 3});
      rx.addEntries([const MapEntry('d', 4)]);
      expect(rx.value, {'b': 2, 'c': 3, 'd': 4});

      int factoryCalls = 0;
      expect(
        rx.putIfAbsent('b', () {
          factoryCalls++;
          return 0;
        }),
        2,
      );
      expect(factoryCalls, 0);
      expect(rx.putIfAbsent('e', () => 5), 5);

      rx.removeWhere((k, v) => v.isEven);
      expect(rx.value, {'c': 3, 'e': 5});

      rx.updateAll((k, v) => v * 10);
      expect(rx.value, {'c': 30, 'e': 50});

      rx.clear();
      expect(rx.value, isEmpty);
    });

    test('updateKey throws ArgumentError when key missing without ifAbsent',
        () {
      final rx = RxMap<String, int>({});
      expect(
        () => rx.updateKey('missing', (v) => v + 1),
        throwsArgumentError,
      );
    });
  });

  group('RxMap safe access and functional helpers', () {
    test('accessors, forEach, map, cast, refresh', () {
      final rx = RxMap<String, int>({'a': 1, 'b': 2});
      expect(rx['a'], 1);
      expect(rx['missing'], isNull);
      expect(rx.keyOr('b', 99), 2);
      expect(rx.keyOr('x', 99), 99);
      expect(rx.containsKey('a'), true);
      expect(rx.containsValue(2), true);
      expect(rx.keys, containsAll(['a', 'b']));
      expect(rx.values, containsAll([1, 2]));
      expect(rx.entries.map((e) => e.key), contains('a'));
      expect(rx.length, 2);
      expect(rx.isEmpty, false);
      expect(rx.isNotEmpty, true);

      int total = 0;
      rx.forEach((_, v) => total += v);
      expect(total, 3);

      expect(
        rx.map<String, String>((k, v) => MapEntry(k, v.toString())),
        {'a': '1', 'b': '2'},
      );
      expect(rx.cast<String, num>()['a'], 1);

      int notified = 0;
      rx.addListener(() => notified++);
      rx.refresh();
      expect(notified, 1);
    });
  });
}
