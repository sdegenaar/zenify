import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/reactive/reactive.dart';

void main() {
  group('RxInt extensions', () {
    test('increment, decrement, multiply, divide, modulo, power', () {
      final count = 5.obs();
      count.increment();
      expect(count.value, 6);
      count.increment(3);
      expect(count.value, 9);
      count.decrement();
      expect(count.value, 8);
      count.decrement(2);
      expect(count.value, 6);

      final num = 10.obs();
      num.multiply(3);
      expect(num.value, 30);
      num.divide(6);
      expect(num.value, 5);
      num.divide(0); // safely logged, value unchanged
      expect(num.value, 5);

      final mod = 10.obs();
      mod.modulo(3);
      expect(mod.value, 1);
      mod.modulo(0);
      expect(mod.value, 1);

      final pow = 2.obs();
      pow.power(4);
      expect(pow.value, 16);
      pow.power(0);
      expect(pow.value, 1);
      pow.power(-1);
      expect(pow.value, 1);
    });

    test('number property getters', () {
      final even = 4.obs();
      final odd = 5.obs();
      final negative = (-3).obs();
      expect(even.isEven, true);
      expect(even.isOdd, false);
      expect(odd.isOdd, true);
      expect(negative.isNegative, true);
      expect(negative.abs, 3);
      expect(0.obs().sign, 0);
      expect(5.obs().sign, 1);
      expect((-5).obs().sign, -1);
    });
  });

  group('RxDouble extensions', () {
    test('increment, decrement, multiply, divide', () {
      final d = 1.5.obs();
      d.increment(0.5);
      expect(d.value, closeTo(2.0, 0.001));
      d.decrement(1.0);
      expect(d.value, closeTo(1.0, 0.001));

      final d2 = 4.0.obs();
      d2.multiply(2.5);
      expect(d2.value, closeTo(10.0, 0.001));
      d2.divide(5.0);
      expect(d2.value, closeTo(2.0, 0.001));
      d2.divide(0); // safely logged, unchanged
      expect(d2.value, closeTo(2.0, 0.001));
    });

    test('property getters and rounding', () {
      expect((-1.5).obs().isNegative, true);
      expect((-1.5).obs().abs, closeTo(1.5, 0.001));
      expect(3.7.obs().isFinite, true);
      expect(double.infinity.obs().isInfinite, true);
      expect(double.nan.obs().isNaN, true);

      final d = 2.7.obs();
      d.round();
      expect(d.value, closeTo(3.0, 0.001));

      final d2 = 2.7.obs();
      d2.floor();
      expect(d2.value, closeTo(2.0, 0.001));

      final d3 = 2.1.obs();
      d3.ceil();
      expect(d3.value, closeTo(3.0, 0.001));

      final d4 = 2.9.obs();
      d4.truncate();
      expect(d4.value, closeTo(2.0, 0.001));
    });
  });

  group('RxBool extensions', () {
    test('toggle, setTrue, setFalse, isTrue, isFalse', () {
      final flag = false.obs();
      expect(flag.isFalse, true);
      expect(flag.isTrue, false);

      flag.toggle();
      expect(flag.isTrue, true);
      flag.toggle();
      expect(flag.isFalse, true);

      flag.setTrue();
      expect(flag.value, true);
      flag.setFalse();
      expect(flag.value, false);
    });
  });

  group('RxString extensions', () {
    test('append, prepend, case conversion, trim, clear, replace', () {
      final text = 'hello'.obs();
      text.append(' world');
      expect(text.value, 'hello world');
      text.prepend('say ');
      expect(text.value, 'say hello world');
      text.toUpperCase();
      expect(text.value, 'SAY HELLO WORLD');
      text.toLowerCase();
      expect(text.value, 'say hello world');

      final padded = '  hello  '.obs();
      padded.trim();
      expect(padded.value, 'hello');
      padded.clear();
      expect(padded.isEmpty, true);

      final replaced = 'hello world'.obs();
      replaced.replace('world', 'dart');
      expect(replaced.value, 'hello dart');
    });

    test('property getters, search, substring, split', () {
      final text = 'hello world'.obs();
      expect(text.length, 11);
      expect(text.isEmpty, false);
      expect(text.isNotEmpty, true);
      expect(text.contains('world'), true);
      expect(text.startsWith('hello'), true);
      expect(text.endsWith('world'), true);

      final repeated = 'abcabc'.obs();
      expect(repeated.indexOf('b'), 1);
      expect(repeated.lastIndexOf('b'), 4);

      expect('hello'.obs().substring(1, 3), 'el');
      expect('a,b,c'.obs().split(','), ['a', 'b', 'c']);
    });
  });
}
