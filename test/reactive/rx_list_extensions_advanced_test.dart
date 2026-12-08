import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';

void main() {
  setUp(Zen.init);
  tearDown(Zen.reset);

  group('RxList.insertAll & assignAll', () {
    test('insertAll succeeds with valid index', () {
      final rx = RxList<int>([1, 2, 3]);
      rx.insertAll(1, [10, 20]);
      expect(rx.value, [1, 10, 20, 2, 3]);
    });

    test('insertAll logs failure on bad index without mutating', () {
      final rx = RxList<int>([1, 2, 3]);
      expect(() => rx.insertAll(-1, [9]), returnsNormally);
      expect(() => rx.insertAll(10, [9]), returnsNormally);
      expect(rx.value, [1, 2, 3]);
    });

    test('assignAll replaces all elements and notifies listeners', () {
      final rx = RxList<int>([1, 2, 3]);
      int notified = 0;
      rx.addListener(() => notified++);

      rx.assignAll([10, 20]);
      expect(rx.value, [10, 20]);
      expect(notified, 1);

      rx.assignAll([]);
      expect(rx.value, isEmpty);
    });
  });

  group('RxList.replaceRange', () {
    test('succeeds with valid range', () {
      final rx = RxList<int>([1, 2, 3, 4]);
      rx.replaceRange(1, 3, [10, 20]);
      expect(rx.value, [1, 10, 20, 4]);
    });

    test('logs failure safely on invalid start or end', () {
      final rx = RxList<int>([1, 2, 3]);
      expect(() => rx.replaceRange(-1, 2, [9]), returnsNormally);
      expect(() => rx.replaceRange(2, 1, [9]), returnsNormally);
      expect(() => rx.replaceRange(0, 10, [9]), returnsNormally);
      expect(rx.value, [1, 2, 3]);
    });
  });

  group('RxList.[]= operator', () {
    test('valid assignment updates value', () {
      final rx = RxList<int>([1, 2, 3]);
      rx[1] = 99;
      expect(rx.value, [1, 99, 3]);
    });

    test('out-of-bounds assignment logs error safely', () {
      final rx = RxList<int>([1, 2, 3]);
      expect(() => rx[10] = 99, returnsNormally);
      expect(() => rx[-1] = 99, returnsNormally);
      expect(rx.value, [1, 2, 3]);
    });
  });

  group('RxList.elementAtOrNull', () {
    test('returns element for valid index and null out of bounds', () {
      final rx = RxList<int>([10, 20, 30]);
      expect(rx.elementAtOrNull(1), 20);
      expect(rx.elementAtOrNull(-1), isNull);
      expect(rx.elementAtOrNull(99), isNull);
    });
  });

  group('RxList mutation methods', () {
    test('add, remove, removeAt, insert, clear, addAll', () {
      final rx = RxList<int>([1]);
      rx.add(2);
      expect(rx.value, [1, 2]);
      expect(rx.remove(99), false);
      expect(rx.removeAt(99), isNull);
      expect(() => rx.insert(-1, 9), returnsNormally);
      rx.addAll([3, 4]);
      expect(rx.value, [1, 2, 3, 4]);
      rx.clear();
      expect(rx.value, isEmpty);
    });

    test('removeWhere, retainWhere, sort, shuffle, refresh', () {
      final rx = RxList<int>([3, 1, 4, 2]);
      rx.removeWhere((e) => e == 4);
      expect(rx.value, [3, 1, 2]);
      rx.retainWhere((e) => e > 1);
      expect(rx.value, [3, 2]);
      rx.sort();
      expect(rx.value, [2, 3]);
      rx.sort((a, b) => b.compareTo(a));
      expect(rx.value, [3, 2]);
      rx.shuffle();
      expect(rx.length, 2);

      int notified = 0;
      rx.addListener(() => notified++);
      rx.refresh();
      expect(notified, 1);
    });
  });

  group('RxList.bulkUpdate', () {
    test('applies changes atomically', () {
      final rx = RxList<int>([1, 2, 3]);
      int notifications = 0;
      rx.addListener(() => notifications++);

      rx.bulkUpdate((list) {
        list.add(4);
        list.remove(1);
      });

      expect(rx.value, [2, 3, 4]);
      expect(notifications, 1);
    });

    test('logs error and preserves original value on exception', () {
      final rx = RxList<int>([1, 2, 3]);
      expect(
        () => rx.bulkUpdate((_) => throw Exception('bulk error')),
        returnsNormally,
      );
      expect(rx.value, [1, 2, 3]);
    });
  });
}
