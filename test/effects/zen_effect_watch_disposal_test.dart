// test/effects/zen_effect_watch_disposal_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';

class _EffectHostController extends ZenController {}

void main() {
  setUp(Zen.init);
  tearDown(Zen.reset);

  group('ZenEffectWatch auto-disposal', () {
    test('disposing controller disposes watchers registered via effect.watch()',
        () {
      final controller = _EffectHostController();
      final effect = ZenEffect<String>(name: 'profile');

      int dataCalls = 0;
      int loadingCalls = 0;
      int errorCalls = 0;

      effect.watch(
        controller,
        onData: (_) => dataCalls++,
        onLoading: (_) => loadingCalls++,
        onError: (_) => errorCalls++,
      );

      effect.loading();
      effect.success('Alice');
      effect.setError(Exception('oops'));

      expect(loadingCalls, greaterThanOrEqualTo(1));
      expect(dataCalls, 1);
      expect(errorCalls, 1);

      // Dispose controller — all effect watchers must detach
      controller.dispose();

      final prevData = dataCalls;
      final prevLoading = loadingCalls;
      final prevError = errorCalls;

      effect.loading();
      effect.success('Bob');
      effect.setError(Exception('second'));

      expect(dataCalls, prevData);
      expect(loadingCalls, prevLoading);
      expect(errorCalls, prevError);

      effect.dispose();
    });

    test('effect.watch on already disposed controller returns safe no-op', () {
      final controller = _EffectHostController();
      controller.dispose();
      final effect = ZenEffect<int>(name: 'noop');

      int calls = 0;
      final disposeFn = effect.watch(controller, onData: (_) => calls++);
      effect.success(42);
      expect(calls, 0);
      expect(disposeFn, returnsNormally);

      effect.dispose();
    });
  });
}
