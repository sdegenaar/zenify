import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/reactive/reactive.dart';

void main() {
  group('RxException', () {
    test('stores message, originalError, stackTrace, and timestamp', () {
      final stack = StackTrace.current;
      final now = DateTime.utc(2026, 1, 1);
      final ex = RxException(
        'failed',
        originalError: StateError('root'),
        stackTrace: stack,
        timestamp: now,
      );

      expect(ex.message, 'failed');
      expect(ex.originalError, isA<StateError>());
      expect(ex.stackTrace, same(stack));
      expect(ex.timestamp, now);
      expect(ex.toString(), contains('RxException: failed'));
      expect(ex.toString(), contains('Caused by:'));
      expect(ex.toString(), contains('At: 2026-01-01'));
    });

    test('withTimestamp sets timestamp automatically', () {
      final ex = RxException.withTimestamp('boom');
      expect(ex.timestamp, isNotNull);
      expect(ex.toString(), contains('RxException: boom'));
      expect(ex.toString(), isNot(contains('Caused by:')));
    });

    test('const constructor without optional fields formats cleanly', () {
      const ex = RxException('minimal');
      expect(ex.toString(), 'RxException: minimal');
    });
  });
}
