import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/reactive/reactive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Rx Extensions 100% Coverage Tests', () {
    test('RxDouble sign and error paths', () {
      final pos = 5.5.obs();
      final neg = (-3.2).obs();
      final zero = 0.0.obs();

      expect(pos.sign, 1.0);
      expect(neg.sign, -1.0);
      expect(zero.sign, 0.0);

      final d = 10.0.obs();
      d.divide(0); // logs error internally
      expect(d.value, 10.0);
      d.divide(2);
      expect(d.value, 5.0);
    });

    test('RxInt error logging convenience paths', () {
      final n = 10.obs();
      n.divide(0);
      n.modulo(0);
      n.power(-1);
      expect(n.value, 10);

      final base = 2.obs();
      base.power(3);
      expect(base.value, 8);
    });

    test('RxList rxFirst, rxLast, and error paths', () {
      final list = <String>['a', 'b', 'c'].obs();
      list.refresh();

      final emptyList = <int>[].obs();
      expect(emptyList.rxFirst.value, isNull);
      expect(emptyList.rxLast.value, isNull);

      expect(list.rxFirst.value, 'a');
      expect(list.rxLast.value, 'c');

      // Invalid index operations log error safely without throwing
      list.insert(-1, 'invalid');
      list.insertAll(-1, ['invalid']);
      list.removeAt(999);
      list.replaceRange(0, 999, ['invalid']);

      list.removeWhere((e) => e == 'b');
      expect(list.value, ['a', 'c']);
    });

    test('RxMap refresh and updateAll paths', () {
      final map = <String, int>{'a': 1}.obs();
      map.refresh();

      map.updateAll((k, v) => v + 1);
      expect(map['a'], 2);
    });

    test('RxSet refresh path', () {
      final set = <String>{'a', 'b'}.obs();
      set.refresh();
    });

    test('RxComputed initialization error', () {
      expect(
        () => RxComputed<int>(() => throw Exception('Init computed error')),
        throwsA(isA<Exception>()),
      );
    });

    test('RxFuture error wrapping and refresh without factory', () async {
      final completer = Completer<String>();
      final futureRx = RxFuture<String>(completer.future);
      completer.completeError(Exception('raw error'));
      await Future.delayed(Duration.zero);
      expect(futureRx.hasError, isTrue);
      expect(futureRx.originalError, isA<Exception>());

      final withFuture = RxFuture<String>(Future.value('ok'));
      withFuture.refresh();
      final emptyFuture = RxFuture<String>();
      emptyFuture.refresh();

      final factoryFuture = RxFuture<String>.fromFactory(() async => 'fresh');
      factoryFuture.refresh();
      await Future.delayed(Duration.zero);
      expect(factoryFuture.data, 'fresh');
    });

    test('RxTimer start, tick, and complete', () async {
      var completed = false;
      final timer = RxTimer(
        const Duration(milliseconds: 30),
        interval: const Duration(milliseconds: 10),
        onComplete: () => completed = true,
      );

      timer.start();
      await Future.delayed(const Duration(milliseconds: 60));
      expect(completed, isTrue);
      expect(timer.value, lessThanOrEqualTo(Duration.zero));
      timer.stop();
    });
  });
}
