import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/reactive/reactive.dart';

void main() {
  group('RxSet mutation methods', () {
    test('add inserts item and skips duplicate notify', () {
      final set = <int>{}.obs();
      var notifications = 0;
      set.addListener(() => notifications++);

      expect(set.add(5), true);
      expect(set.value, {5});
      expect(notifications, 1);

      expect(set.add(5), false);
      expect(notifications, 1);
    });

    test('remove deletes item and returns false when missing', () {
      final set = {1, 2}.obs();
      expect(set.remove(1), true);
      expect(set.remove(99), false);
      expect(set.value, {2});
    });

    test('clear empties non-empty set and skips empty notify', () {
      final set = {1, 2, 3}.obs();
      var notifications = 0;
      set.addListener(() => notifications++);
      set.clear();
      expect(set.isEmpty, true);
      expect(notifications, 1);

      set.clear();
      expect(notifications, 1);
    });

    test('addAll, removeAll, removeWhere, retainWhere', () {
      final set = {1}.obs();
      var notifications = 0;
      set.addListener(() => notifications++);

      set.addAll([1]); // duplicate only -> no-op
      expect(notifications, 0);

      set.addAll([2, 3, 4]);
      expect(set.value, {1, 2, 3, 4});
      expect(notifications, 1);

      set.removeAll([99]); // none matching -> no-op
      expect(notifications, 1);

      set.removeAll([4]);
      expect(set.value, {1, 2, 3});

      set.removeWhere((x) => x == 1);
      expect(set.value, {2, 3});

      set.retainWhere((x) => x == 2);
      expect(set.value, {2});
    });
  });

  group('RxSet query operations', () {
    test('contains, length, emptiness, set algebra', () {
      final set = {1, 2, 3}.obs();
      expect(set.contains(2), true);
      expect(set.contains(99), false);
      expect(set.length, 3);
      expect(set.isNotEmpty, true);
      expect(<int>{}.obs().isEmpty, true);
      expect(set.intersection({2, 3, 4}), {2, 3});
      expect(set.union({3, 4}), {1, 2, 3, 4});
      expect(set.difference({2}), {1, 3});
    });

    test('any, every, map, where, forEach, safe nullable getters', () {
      final set = {1, 2, 3, 4}.obs();
      expect(set.any((x) => x > 2), true);
      expect({2, 4, 6}.obs().every((x) => x.isEven), true);
      expect(set.every((x) => x.isEven), false);
      expect(set.map((x) => x * 2).toSet(), {2, 4, 6, 8});
      expect(set.where((x) => x.isOdd).toSet(), {1, 3});

      var sum = 0;
      set.forEach((x) => sum += x);
      expect(sum, 10);

      expect(<int>{}.obs().firstOrNull, isNull);
      expect({42}.obs().firstOrNull, 42);
      expect(<int>{}.obs().lastOrNull, isNull);
      expect({1, 2}.obs().lastOrNull, 2);
      expect({42}.obs().singleOrNull, 42);
      expect(<int>{}.obs().singleOrNull, isNull);
      expect({1, 2}.obs().singleOrNull, isNull);
    });
  });

  group('RxSet conversions', () {
    test('toList, toSet, join, refresh', () {
      final set = {1, 2, 3}.obs();
      expect(set.toList()..sort(), [1, 2, 3]);
      expect(set.toSet(), {1, 2, 3});

      final strs = {'a'}.obs();
      strs.addAll(['b', 'c']);
      expect(strs.join('-'), contains('-'));

      var count = 0;
      set.addListener(() => count++);
      set.refresh();
      expect(count, 1);
    });
  });
}
