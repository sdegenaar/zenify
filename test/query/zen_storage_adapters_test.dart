import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';

/// Simulates the opaque-JSON string storage pattern used by our documented
/// `SharedPreferencesAsync`, `Drift`, `Hive CE`, and `FlutterSecureStorage`
/// recipes (storing `jsonEncode(json)` under prefixed string keys).
class _OpaqueJsonStringStorage implements ZenStorage {
  static const String _prefix = 'zen_query_';
  final Map<String, String> _rawStore = {};

  String _key(String key) => '$_prefix$key';

  @override
  Future<void> write(String key, Map<String, dynamic> json) async {
    _rawStore[_key(key)] = jsonEncode(json);
  }

  @override
  Future<Map<String, dynamic>?> read(String key) async {
    try {
      final raw = _rawStore[_key(key)];
      if (raw == null) return null;
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      await delete(key);
      return null;
    }
  }

  @override
  Future<void> delete(String key) async {
    _rawStore.remove(_key(key));
  }

  void corruptRaw(String key, String raw) {
    _rawStore[_key(key)] = raw;
  }

  bool containsRawKey(String key) => _rawStore.containsKey(_key(key));
}

void main() {
  group('InMemoryStorage', () {
    test('write and read round-trips correctly', () async {
      final storage = InMemoryStorage();

      await storage.write('key', {'value': 'test'});
      final result = await storage.read('key');

      expect(result, isNotNull);
      expect(result!['value'], 'test');
    });

    test('read returns null for missing key', () async {
      final storage = InMemoryStorage();
      expect(await storage.read('missing'), isNull);
    });

    test('delete removes the key', () async {
      final storage = InMemoryStorage();
      await storage.write('key', {'data': 1});
      await storage.delete('key');
      expect(await storage.read('key'), isNull);
    });

    test('delete on nonexistent key does not throw', () async {
      final storage = InMemoryStorage();
      await expectLater(storage.delete('never-existed'), completes);
    });

    test('clear removes all entries', () async {
      final storage = InMemoryStorage();
      await storage.write('a', {'data': 1});
      await storage.write('b', {'data': 2});

      storage.clear();

      expect(await storage.read('a'), isNull);
      expect(await storage.read('b'), isNull);
      expect(storage.length, 0);
    });

    test('keys returns all stored keys', () async {
      final storage = InMemoryStorage();
      await storage.write('x', {});
      await storage.write('y', {});

      expect(storage.keys, containsAll(['x', 'y']));
    });

    test('containsKey returns correct result', () async {
      final storage = InMemoryStorage();
      await storage.write('exists', {});

      expect(storage.containsKey('exists'), isTrue);
      expect(storage.containsKey('missing'), isFalse);
    });

    test('returned map is a copy — mutations do not affect stored data',
        () async {
      final storage = InMemoryStorage();
      await storage.write('key', {'count': 0});

      final result = await storage.read('key');
      result!['count'] = 999; // mutate the returned copy

      final result2 = await storage.read('key');
      expect(result2!['count'], 0); // original unchanged
    });

    test('overwrite replaces existing value', () async {
      final storage = InMemoryStorage();
      await storage.write('key', {'v': 1});
      await storage.write('key', {'v': 2});

      expect((await storage.read('key'))!['v'], 2);
    });

    test('length tracks correctly through writes and deletes', () async {
      final storage = InMemoryStorage();
      expect(storage.length, 0);

      await storage.write('a', {});
      expect(storage.length, 1);

      await storage.write('b', {});
      expect(storage.length, 2);

      await storage.delete('a');
      expect(storage.length, 1);
    });

    test('handles nested JSON structures', () async {
      final storage = InMemoryStorage();

      final complex = {
        'data': {
          'users': [
            {'id': 1, 'name': 'Alice', 'active': true},
            {'id': 2, 'name': 'Bob', 'active': false},
          ],
          'meta': {'total': 2, 'page': 1},
        },
        'timestamp': 9999,
        'version': 1,
      };

      await storage.write('complex', complex);
      final result = await storage.read('complex');

      expect(result, isNotNull);
      final users = result!['data']['users'] as List;
      expect(users.length, 2);
      expect(users[0]['name'], 'Alice');
      expect(result['data']['meta']['total'], 2);
    });

    test('two independent instances have separate stores', () async {
      final storage1 = InMemoryStorage();
      final storage2 = InMemoryStorage();

      await storage1.write('key', {'from': 'storage1'});

      expect(await storage1.read('key'), isNotNull);
      expect(await storage2.read('key'), isNull); // storage2 is independent
    });
  });

  group('ZenStorage integration with ZenQuery', () {
    setUp(() {
      Zen.init();
    });

    tearDown(() {
      Zen.reset();
    });

    test('InMemoryStorage persists query data end-to-end', () async {
      final storage = InMemoryStorage();
      ZenQueryCache.instance.setStorage(storage);
      Zen.testMode().clearQueryCache();

      final query = ZenQuery<int>(
        queryKey: 'persist-memory',
        fetcher: (_) async => 42,
        config: ZenQueryConfig(
          persist: true,
          toJson: (data) => {'number': data},
          fromJson: (json) => json['number'] as int,
        ),
      );

      await query.fetch();

      expect(storage.containsKey('persist-memory'), isTrue);
      final stored = await storage.read('persist-memory');
      expect(stored!['data']['number'], 42);
    });

    test('hydration from InMemoryStorage pre-populates query data', () async {
      final storage = InMemoryStorage();

      // Pre-populate as if a previous session had stored this
      await storage.write('hydrate-memory', {
        'data': {'value': 'hydrated-from-memory'},
        'timestamp': DateTime.now().millisecondsSinceEpoch,
        'version': 1,
      });

      ZenQueryCache.instance.setStorage(storage);
      Zen.testMode().clearQueryCache();

      final query = ZenQuery<String>(
        queryKey: 'hydrate-memory',
        fetcher: (_) async => 'network-value',
        config: ZenQueryConfig(
          persist: true,
          toJson: (data) => {'value': data},
          fromJson: (json) => json['value'] as String,
          refetchOnMount: RefetchBehavior.never,
        ),
      );

      await Future.delayed(const Duration(milliseconds: 50));

      expect(query.data.value, 'hydrated-from-memory');
      expect(query.status.value, ZenQueryStatus.success);
    });

    test('InMemoryStorage is a valid ZenStorage interface', () {
      // Verify InMemoryStorage satisfies the ZenStorage contract
      final ZenStorage storage = InMemoryStorage();
      expect(storage, isA<ZenStorage>());
    });
  });

  group('Opaque-JSON ZenStorage contract (query cache + mutation queue)', () {
    late _OpaqueJsonStringStorage storage;
    late StreamController<bool> net;

    setUp(() async {
      storage = _OpaqueJsonStringStorage();
      net = StreamController<bool>.broadcast();
      await Zen.init(
        storage: storage,
        mutationHandlers: {'save_note': (_) async {}},
        registerDevTools: false,
      );
      ZenQueryCache.instance.configureForTesting(useRealTimers: false);
      Zen.setNetworkStream(net.stream);
    });

    tearDown(() async {
      await net.close();
      Zen.reset();
    });

    test('persists nested query data and offline mutation queue together',
        () async {
      // 1. Persist a nested-map query entry
      final query = ZenQuery<Map<String, dynamic>>(
        queryKey: ['notes', 'detail'],
        fetcher: (_) async => {
          'id': 7,
          'meta': {
            'author': 'Ada',
            'tags': ['dart', 'flutter']
          },
        },
        config: ZenQueryConfig(
          persist: true,
          toJson: (d) => d,
          fromJson: (json) => json,
        ),
      );
      await query.fetch();

      // 2. Enqueue an offline mutation through the exact same ZenStorage
      net.add(false);
      await Future.delayed(Duration.zero);

      final mutation = ZenMutation<void, Map<String, dynamic>>(
        mutationKey: 'save_note',
        mutationFn: (_) async {},
      );
      await mutation.mutate({
        'id': 7,
        'nested': {'title': 'Offline Draft'},
      });

      expect(ZenMutationQueue.instance.pendingCount, 1);
      expect(storage.containsRawKey('zen_mutation_queue'), isTrue);

      // 3. Reset in-memory state and re-initialize from the same opaque store
      final replayedPayloads = <Map<String, dynamic>>[];
      Zen.reset();
      await Zen.init(
        storage: storage,
        mutationHandlers: {
          'save_note': (payload) async {
            replayedPayloads.add(payload);
          },
        },
        registerDevTools: false,
      );
      ZenQueryCache.instance.configureForTesting(useRealTimers: false);

      // Wait for automatic startup replay of the restored offline mutation
      await Future.delayed(Duration.zero);
      expect(replayedPayloads, hasLength(1));
      expect(replayedPayloads.first['id'], 7);
      expect(
        (replayedPayloads.first['nested'] as Map<String, dynamic>)['title'],
        'Offline Draft',
      );
      expect(ZenMutationQueue.instance.pendingCount, 0);

      // Hydrate query back from JSON string storage with nested Map<String, dynamic>
      final hydrated =
          await ZenQueryCache.instance.hydrate<Map<String, dynamic>>(
        query.cacheKey,
        ZenQueryConfig(
          persist: true,
          toJson: (d) => d,
          fromJson: (json) => json,
        ),
      );
      expect(hydrated, isNotNull);
      expect((hydrated!['meta'] as Map<String, dynamic>)['author'], 'Ada');

      // Verify corrupted entry self-heals to null and removes raw key
      storage.corruptRaw('corrupt_key', '{not-valid-json');
      expect(await storage.read('corrupt_key'), isNull);
      expect(storage.containsRawKey('corrupt_key'), isFalse);
    });
  });
}
