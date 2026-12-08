import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/reactive/reactive.dart';

void main() {
  group('RxTesting.expectRxException', () {
    test('passes when RxException has expected message', () {
      RxTesting.expectRxException(
        () => throw const RxException('boom'),
        'boom',
      );
    });

    test('throws if no exception thrown', () {
      expect(
        () => RxTesting.expectRxException(() {}, 'expected'),
        throwsA(isA<Exception>()),
      );
    });

    test('throws if wrong exception type thrown', () {
      expect(
        () => RxTesting.expectRxException(
          () => throw Exception('not rx'),
          'not rx',
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('throws if message does not match', () {
      expect(
        () => RxTesting.expectRxException(
          () => throw const RxException('actual message'),
          'different message',
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('checks originalError type when provided', () {
      RxTesting.expectRxException(
        () => throw RxException('err', originalError: 42),
        'err',
        expectedOriginalError: int,
      );
    });

    test('throws if originalError type does not match', () {
      expect(
        () => RxTesting.expectRxException(
          () => throw RxException('err', originalError: 'string'),
          'err',
          expectedOriginalError: int,
        ),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('RxTesting.expectRxChange', () {
    test('completes when value changes to expected', () async {
      final rx = 0.obs();
      Future.delayed(const Duration(milliseconds: 10), () => rx.value = 5);
      await RxTesting.expectRxChange(rx, 5);
      expect(rx.value, 5);
    });

    test('throws on timeout if value never reaches expected', () async {
      final rx = 0.obs();
      expect(
        () => RxTesting.expectRxChange(
          rx,
          999,
          timeout: const Duration(milliseconds: 20),
        ),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('RxTesting.expectRxNoChange', () {
    test('passes if value does not change', () async {
      final rx = 'stable'.obs();
      await RxTesting.expectRxNoChange(rx, const Duration(milliseconds: 20));
    });

    test('throws if value changes during duration', () async {
      final rx = 0.obs();
      Future.delayed(const Duration(milliseconds: 10), () => rx.value = 1);
      expect(
        () => RxTesting.expectRxNoChange(rx, const Duration(milliseconds: 30)),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('RxTesting.createMock', () {
    test('creates Rx with given initial value', () {
      final mock = RxTesting.createMock(100);
      expect(mock.value, 100);
    });

    test('mock is mutable', () {
      final mock = RxTesting.createMock('hello');
      mock.value = 'world';
      expect(mock.value, 'world');
    });
  });

  group('RxTesting.expectAllEqual', () {
    test('passes when all values match', () {
      final rxs = [1.obs(), 1.obs(), 1.obs()];
      RxTesting.expectAllEqual(rxs, 1);
    });

    test('throws when one value differs', () {
      final rxs = [1.obs(), 2.obs(), 1.obs()];
      expect(
        () => RxTesting.expectAllEqual(rxs, 1),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('RxTesting.expectDisposed / expectNotDisposed', () {
    test('expectDisposed passes for disposed Rx', () {
      final rx = 0.obs();
      rx.dispose();
      RxTesting.expectDisposed(rx);
    });

    test('expectDisposed throws for live Rx', () {
      final rx = 0.obs();
      expect(() => RxTesting.expectDisposed(rx), throwsA(isA<Exception>()));
    });

    test('expectNotDisposed passes for live Rx', () {
      final rx = 'alive'.obs();
      RxTesting.expectNotDisposed(rx);
    });

    test('expectNotDisposed throws for disposed Rx', () {
      final rx = 0.obs();
      rx.dispose();
      expect(() => RxTesting.expectNotDisposed(rx), throwsA(isA<Exception>()));
    });
  });
}
