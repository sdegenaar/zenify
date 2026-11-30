// test/query/zen_mutation_offline_v25_test.dart
import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';
import '../widget_test_helpers.dart';

class _ValidationException implements Exception {
  final String message;
  const _ValidationException(this.message);
}

void main() {
  late StreamController<bool> network;

  setUp(() async {
    await Zen.init(registerDevTools: false);
    ZenQueryCache.instance.configureForTesting(useRealTimers: false);
    network = StreamController<bool>.broadcast();
    Zen.setNetworkStream(network.stream);
  });

  tearDown(() async {
    await network.close();
    Zen.reset();
  });

  group('ZenMutationStatus.queued & mutation.when(queued:)', () {
    testWidgets(
        'offline mutation enters queued state and renders queued builder',
        (tester) async {
      network.add(false);
      await tester.pump();

      final mutation = ZenMutation<String, Map<String, dynamic>>(
        mutationKey: 'save_note',
        mutationFn: (_) async => 'saved',
      );

      await tester.pumpWidget(
        TestApp(
          home: Column(
            children: [
              mutation.when(
                idle: () => const Text('IDLE_CUSTOM'),
                queued: () => const Text('QUEUED_OFFLINE'),
              ),
              // Also verify fallback to idle when queued callback is omitted
              mutation.when(
                idle: () => const Text('FALLBACK_IDLE'),
              ),
            ],
          ),
        ),
      );

      expect(find.text('IDLE_CUSTOM'), findsOneWidget);
      expect(find.text('FALLBACK_IDLE'), findsOneWidget);

      await mutation.mutate({'title': 'Offline note'});
      await tester.pump();

      expect(mutation.status.value, ZenMutationStatus.queued);
      expect(mutation.isQueued, true);
      expect(mutation.isLoading.value, false);
      expect(mutation.error.value, isNull);
      expect(find.text('QUEUED_OFFLINE'), findsOneWidget);
      expect(find.text('FALLBACK_IDLE'), findsOneWidget);

      mutation.dispose();
    });
  });

  group('Reactive ZenMutation.isMutatingKey & activeMutationsForKey', () {
    testWidgets('ZenObserver tracks only the specific mutationKey',
        (tester) async {
      final saveCompleter = Completer<String>();
      final saveMutation = ZenMutation<String, String>(
        mutationKey: 'save',
        mutationFn: (_) => saveCompleter.future,
      );

      var saveBuilds = 0;
      var deleteBuilds = 0;

      await tester.pumpWidget(
        TestApp(
          home: Column(
            children: [
              ZenObserver(() {
                saveBuilds++;
                return Text(
                  'save:${ZenMutation.isMutatingKey('save')}:${ZenMutation.activeMutationsForKey('save')}',
                );
              }),
              ZenObserver(() {
                deleteBuilds++;
                return Text('delete:${ZenMutation.isMutatingKey('delete')}');
              }),
            ],
          ),
        ),
      );

      expect(find.text('save:false:0'), findsOneWidget);
      expect(find.text('delete:false'), findsOneWidget);
      expect(saveBuilds, 1);
      expect(deleteBuilds, 1);

      final fut = saveMutation.mutate('doc');
      await tester.pump();

      expect(find.text('save:true:1'), findsOneWidget);
      expect(saveBuilds, 2);
      expect(deleteBuilds, 1); // unaffected key did NOT rebuild!

      saveCompleter.complete('ok');
      await fut;
      await tester.pump();

      expect(find.text('save:false:0'), findsOneWidget);
      expect(saveBuilds, 3);
      expect(deleteBuilds, 1);

      saveMutation.dispose();
    });
  });

  group('ZenMutationQueue maxRetries, shouldRetry & dead-letter queue', () {
    ZenMutationJob makeJob(String id, String key) => ZenMutationJob(
          id: id,
          mutationKey: key,
          action: ZenMutationAction.update,
          payload: {'id': id},
          createdAt: DateTime(2026, 1, 1),
        );

    test('configure validates maxRetries >= 1', () {
      expect(
        () => ZenMutationQueue.instance.configure(maxRetries: 0),
        throwsArgumentError,
      );
    });

    test(
        'moves job to deadLetterJobs after maxRetries and unblocks subsequent FIFO jobs',
        () async {
      final queue = ZenMutationQueue.instance;
      final deadLetters = <(ZenMutationJob, Object)>[];
      final executed = <String>[];

      queue.configure(
        maxRetries: 2,
        onDeadLetter: (job, err) => deadLetters.add((job, err)),
      );
      expect(queue.maxRetries, 2);

      queue.registerHandlers({
        'op': (payload) async {
          if (payload['id'] == 'poison') {
            throw StateError('500 persistent');
          }
          executed.add(payload['id'] as String);
        },
      });

      queue.add(makeJob('poison', 'op'));
      queue.add(makeJob('good', 'op'));

      // Pass 1: retryCount 0 -> 1 (< 2) -> pauses FIFO pass, 'good' waits
      await queue.process();
      expect(queue.pendingCount, 2);
      expect(queue.pendingJobs.first.retryCount, 1);
      expect(queue.deadLetterCount, 0);
      expect(executed, isEmpty);

      // Pass 2: retryCount 1 -> 2 (>= 2) -> moves 'poison' to dead-letter & replays 'good'!
      await queue.process();
      expect(queue.pendingCount, 0);
      expect(queue.deadLetterCount, 1);
      expect(queue.deadLetterJobs.first.id, 'poison');
      expect(queue.deadLetterJobs.first.retryCount, 2);
      expect(deadLetters.length, 1);
      expect(executed, ['good']);
    });

    test(
        'shouldRetry returning false moves permanent 4xx error straight to deadLetterJobs',
        () async {
      final queue = ZenMutationQueue.instance;
      final executed = <String>[];

      queue.configure(
        maxRetries: 5,
        shouldRetry: (error) => error is! _ValidationException,
      );
      queue.registerHandlers({
        'op': (payload) async {
          if (payload['id'] == 'bad422') {
            throw const _ValidationException('422 invalid');
          }
          executed.add(payload['id'] as String);
        },
      });

      queue.add(makeJob('bad422', 'op'));
      queue.add(makeJob('ok2', 'op'));

      // Single pass immediately dead-letters bad422 and runs ok2
      await queue.process();
      expect(queue.pendingCount, 0);
      expect(queue.deadLetterCount, 1);
      expect(queue.deadLetterJobs.first.id, 'bad422');
      expect(executed, ['ok2']);
    });

    test(
        'persists and restores deadLetterJobs, supports retryDeadLetter and clearDeadLetters',
        () async {
      final storage = InMemoryStorage();
      final queue = ZenMutationQueue.instance;
      await queue.init(storage);

      var shouldFail = true;
      var replayed = false;
      queue.configure(
        maxRetries: 1,
      );
      queue.registerHandlers({
        'sync': (_) async {
          if (shouldFail) throw StateError('fail once');
          replayed = true;
        },
      });

      final original = makeJob('dl-1', 'sync');
      expect(original.copyWith().retryCount, 0);
      queue.add(original);
      await queue.process();
      expect(queue.deadLetterCount, 1);

      // Simulate restart with same storage
      queue.reset();
      await queue.init(storage);
      expect(queue.deadLetterCount, 1);
      expect(queue.deadLetterJobs.first.id, 'dl-1');

      // Unknown id is a safe no-op
      queue.retryDeadLetter('missing-id');
      expect(queue.deadLetterCount, 1);

      // Retry dead-letter job after fixing handler
      shouldFail = false;
      queue.registerHandlers({
        'sync': (_) async {
          replayed = true;
        },
      });
      queue.retryDeadLetter('dl-1');
      await Future.delayed(const Duration(milliseconds: 20));
      expect(replayed, true);
      expect(queue.deadLetterCount, 0);
      expect(queue.pendingCount, 0);

      // Add another dead-letter and clear it
      queue.configure(maxRetries: 1);
      queue.registerHandlers({'boom': (_) async => throw StateError('boom')});
      queue.add(makeJob('dl-2', 'boom'));
      await queue.process();
      expect(queue.deadLetterCount, 1);

      queue.clearDeadLetters();
      expect(queue.deadLetterCount, 0);
    });

    test(
        'safely handles queue mutation during await and throwing onDeadLetter callbacks',
        () async {
      final queue = ZenMutationQueue.instance;
      final executed = <String>[];

      // 1. Removing the running job mid-await then throwing does not throw StateError
      queue.registerHandlers({
        'selfRemove': (payload) async {
          queue.remove(payload['id'] as String);
          throw StateError('failed after removal');
        },
      });
      queue.add(makeJob('rm-1', 'selfRemove'));
      await expectLater(queue.process(), completes);
      expect(queue.pendingCount, 0);

      // 2. Throwing onDeadLetter callback does not block subsequent FIFO jobs
      queue.configure(
        maxRetries: 1,
        onDeadLetter: (_, __) => throw StateError('callback bug'),
      );
      queue.registerHandlers({
        'op': (payload) async {
          if (payload['id'] == 'poison') throw StateError('400');
          executed.add(payload['id'] as String);
        },
      });
      queue.add(makeJob('poison', 'op'));
      queue.add(makeJob('after-poison', 'op'));
      await queue.process();
      expect(queue.deadLetterCount, 1);
      expect(executed, ['after-poison']);
    });
  });
}
