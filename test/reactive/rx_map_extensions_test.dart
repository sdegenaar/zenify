import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/reactive/reactive.dart';

void main() {
  group('RxMap mutation methods', () {
    test('operator []= sets and overwrites keys', () {
      final map = <String, int>{}.obs();
      map['name'] = 100;
      expect(map.value['name'], 100);
      map['name'] = 200;
      expect(map.value['name'], 200);
    });

    test('remove deletes a key and returns value', () {
      final map = {'a': 1, 'b': 2}.obs();
      final removed = map.remove('a');
      expect(removed, 1);
      expect(map.value.containsKey('a'), false);
    });

    test('remove missing key returns null without notifying', () {
      final map = <String, int>{}.obs();
      var notifications = 0;
      map.addListener(() => notifications++);
      expect(map.remove('x'), isNull);
      expect(notifications, 0);
    });

    test('clear empties non-empty map and is no-op on empty map', () {
      final map = {'a': 1, 'b': 2}.obs();
      var notifications = 0;
      map.addListener(() => notifications++);
      map.clear();
      expect(map.isEmpty, true);
      expect(notifications, 1);

      map.clear();
      expect(notifications, 1);
    });

    test('addAll merges another map and is no-op for empty map', () {
      final map = {'a': 1}.obs();
      var notifications = 0;
      map.addListener(() => notifications++);
      map.addAll({});
      expect(notifications, 0);

      map.addAll({'b': 2, 'c': 3});
      expect(map.value.length, 3);
      expect(notifications, 1);
    });

    test('addEntries adds from iterable', () {
      final map = <String, int>{}.obs();
      map.addEntries([const MapEntry('p', 1), const MapEntry('q', 2)]);
      expect(map.value, {'p': 1, 'q': 2});
    });

    test('putIfAbsent inserts missing key and keeps existing key', () {
      final map = <String, int>{}.obs();
      expect(map.putIfAbsent('z', () => 99), 99);
      expect(map.putIfAbsent('z', () => 0), 99);
      expect(map.value['z'], 99);
    });

    test('removeWhere removes matching entries and skips no-op notify', () {
      final map = {'a': 1, 'b': 2, 'c': 3}.obs();
      var notifications = 0;
      map.addListener(() => notifications++);

      map.removeWhere((k, v) => v > 100);
      expect(notifications, 0);

      map.removeWhere((k, v) => v > 1);
      expect(map.value, {'a': 1});
      expect(notifications, 1);
    });

    test('updateAll updates every entry', () {
      final map = {'a': 1, 'b': 2}.obs();
      map.updateAll((k, v) => v + 100);
      expect(map.value, {'a': 101, 'b': 102});
    });

    test('updateKey modifies existing key and supports ifAbsent', () {
      final map = {'a': 1}.obs();
      var count = 0;
      map.addListener(() => count++);

      expect(map.updateKey('a', (v) => v + 10), 11);
      expect(map['a'], 11);
      expect(count, 1);

      expect(map.updateKey('b', (v) => v + 1, ifAbsent: () => 42), 42);
      expect(map['b'], 42);
      expect(count, 2);
    });
  });

  group('RxMap access operators', () {
    test('operator [] reads value or null', () {
      final map = {'x': 42}.obs();
      expect(map['x'], 42);
      expect(map['missing'], isNull);
    });

    test('keyOr returns value or fallback', () {
      final map = {'a': 1}.obs();
      expect(map.keyOr('a', 99), 1);
      expect(map.keyOr('missing', 42), 42);
    });

    test('containsKey, containsValue, keys, values, entries, length, emptiness',
        () {
      final map = {'a': 1, 'b': 2}.obs();
      expect(map.containsKey('a'), true);
      expect(map.containsKey('c'), false);
      expect(map.containsValue(1), true);
      expect(map.containsValue(99), false);
      expect(map.keys.toList()..sort(), ['a', 'b']);
      expect(map.values.toList()..sort(), [1, 2]);
      expect(map.entries.length, 2);
      expect(map.length, 2);
      expect(map.isNotEmpty, true);
      expect(<String, int>{}.obs().isEmpty, true);
    });
  });

  group('RxMap functional operations & reactivity', () {
    test('forEach, map, refresh', () {
      final map = {'a': 1, 'b': 2}.obs();
      final collected = <String>[];
      map.forEach((k, v) => collected.add('$k=$v'));
      expect(collected.length, 2);

      final result = map.map((k, v) => MapEntry(k.toUpperCase(), v * 10));
      expect(result, {'A': 10, 'B': 20});

      var notifications = 0;
      map.addListener(() => notifications++);
      map.refresh();
      expect(notifications, 1);
    });
  });
}
