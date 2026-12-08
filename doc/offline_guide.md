# 📶 Offline-First Guide

Zenify v1.6.0 transforms from a simple data fetcher into a robust **Offline Synchronization Engine**.

> **🚀 Live Demo**: Check out the complete [Offline Example App](../example/lib/demos/06_offline_and_sync) to see these features in action, including optimistic updates and background syncing.

This guide explains how to make your app work flawlessly without an internet connection.

---

## 1. Enabling Offline Support (`ZenStorage`)

Zenify's synchronization engine requires a storage backend to persist query data and mutation queues across app restarts.

### Design Philosophy: Bring Your Own Storage

Zenify ships **zero third-party dependencies** by design. Rather than bundling `shared_preferences`, `drift`, `hive_ce`, or `flutter_secure_storage` (and forcing their platform-channel / SDK churn onto every user), Zenify provides a simple 3-method interface — `ZenStorage` — with production copy-paste recipes below.

```dart
// The full interface — just 3 methods:
abstract class ZenStorage {
  Future<void> write(String key, Map<String, dynamic> json);
  Future<Map<String, dynamic>?> read(String key);
  Future<void> delete(String key);
}
```

> **Important — Opaque JSON Contract:** Treat `json` as an **opaque `Map<String, dynamic>`** (encode/decode the full map). Both `ZenQueryCache` (`{data, timestamp, version}`) and `ZenMutationQueue` (`{queue, deadLetter}` under key `'zen_mutation_queue'`) write through the same `ZenStorage` instance. Never assume top-level keys like `json['data']` or `json['timestamp']` always exist, and always restore nested maps as `Map<String, dynamic>` (not `Map<dynamic, dynamic>`).

### Which Storage Backend Should I Choose?

| Backend | Package | Best For | Encryption |
|---|---|---|---|
| **`SharedPreferencesAsync`** | `shared_preferences` (`>=2.3.0`) | Small/medium JSON caches, quick setup, multi-isolate safe | Plain text |
| **`Hive CE`** | `hive_ce_flutter` | Fast key-value offline caches & large payloads | Optional (`HiveAesCipher`) |
| **`Drift`** | `drift` | Apps already using SQLite/Drift, transactional cleanup & TTL pruning | Optional (SQLCipher) |
| **`FlutterSecureStorage`** | `flutter_secure_storage` | Auth tokens, session/user PII (**attach per-query**, not global cache) | Hardware Keychain / Keystore |
| **`InMemoryStorage`** | Built into `zenify` | Unit/widget tests, CI, debug mode | Ephemeral (RAM) |

---

### Production Recipe 1: `SharedPreferencesAsync` (Recommended Default)

Uses the modern `SharedPreferencesAsync` API (`shared_preferences >=2.3.0`) — no `getInstance()` singleton cache staleness and safe across isolates.

```dart
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zenify/zenify.dart';

class SharedPreferencesStorage implements ZenStorage {
  final String prefix;
  final SharedPreferencesAsync _prefs;

  SharedPreferencesStorage({
    this.prefix = 'zen_query_',
    SharedPreferencesAsync? prefs,
  }) : _prefs = prefs ?? SharedPreferencesAsync();

  String _key(String key) => '$prefix$key';

  @override
  Future<void> write(String key, Map<String, dynamic> json) async {
    try {
      await _prefs.setString(_key(key), jsonEncode(json));
    } catch (e) {
      debugPrint('ZenStorage write failed ($key): $e');
    }
  }

  @override
  Future<Map<String, dynamic>?> read(String key) async {
    try {
      final raw = await _prefs.getString(_key(key));
      if (raw == null) return null;
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (e) {
      debugPrint('ZenStorage read failed ($key): $e');
      await delete(key); // Self-heal corrupted entries
      return null;
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _prefs.remove(_key(key));
    } catch (e) {
      debugPrint('ZenStorage delete failed ($key): $e');
    }
  }

  /// Clears only Zenify's keys — leaves all other preferences intact.
  Future<void> clearAll() async {
    final keys = await _prefs.getKeys();
    for (final k in keys.where((k) => k.startsWith(prefix))) {
      await _prefs.remove(k);
    }
  }
}
```

> **See also**: `example/lib/demos/06_offline_and_sync/storage.dart` for the canonical live demo implementation.

---

### Production Recipe 2: Drift (SQLite)

Stores the entire opaque JSON payload in a single `payload` column so both `ZenQueryCache` entries and `ZenMutationQueue` payloads work without schema crashes.

```dart
import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:zenify/zenify.dart';

// 1. Add this table to your Drift @DriftDatabase(tables: [..., ZenCacheEntries])
class ZenCacheEntries extends Table {
  TextColumn get cacheKey => text()();
  TextColumn get payload => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {cacheKey};
}

// 2. Implement ZenStorage against your AppDatabase
class DriftZenStorage implements ZenStorage {
  final AppDatabase _db;
  final String prefix;

  DriftZenStorage(this._db, {this.prefix = 'zen_query_'});

  String _key(String key) => '$prefix$key';

  @override
  Future<void> write(String key, Map<String, dynamic> json) async {
    try {
      await _db.into(_db.zenCacheEntries).insertOnConflictUpdate(
            ZenCacheEntriesCompanion.insert(
              cacheKey: _key(key),
              payload: jsonEncode(json),
              updatedAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );
    } catch (e) {
      debugPrint('DriftZenStorage write failed ($key): $e');
    }
  }

  @override
  Future<Map<String, dynamic>?> read(String key) async {
    try {
      final row = await (_db.select(_db.zenCacheEntries)
            ..where((t) => t.cacheKey.equals(_key(key))))
          .getSingleOrNull();
      if (row == null) return null;
      final decoded = jsonDecode(row.payload);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (e) {
      debugPrint('DriftZenStorage read failed ($key): $e');
      await delete(key);
      return null;
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await (_db.delete(_db.zenCacheEntries)
            ..where((t) => t.cacheKey.equals(_key(key))))
          .go();
    } catch (e) {
      debugPrint('DriftZenStorage delete failed ($key): $e');
    }
  }

  /// Clears all Zenify cache entries (leaves your other SQLite tables untouched).
  Future<void> clearAll() async {
    await (_db.delete(_db.zenCacheEntries)
          ..where((t) => t.cacheKey.like('$prefix%')))
        .go();
  }
}
```

---

### Production Recipe 3: Hive CE (`hive_ce_flutter`)

Stores JSON strings in a typed `Box<String>` rather than raw `Map` objects. This avoids Hive's `Map<dynamic, dynamic>` nested deserialization pitfall while preserving fast key-value reads and optional AES encryption.

```dart
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';
import 'package:zenify/zenify.dart';

class HiveCeZenStorage implements ZenStorage {
  final String boxName;
  final String prefix;
  final HiveCipher? encryptionCipher;
  Box<String>? _box;

  HiveCeZenStorage({
    this.boxName = 'zenify_cache',
    this.prefix = 'zen_query_',
    this.encryptionCipher,
  });

  String _key(String key) => '$prefix$key';

  /// Call once before `Zen.init(storage: storage)` (or let read/write lazily open).
  Future<Box<String>> init() async {
    return _box ??= await Hive.openBox<String>(
      boxName,
      encryptionCipher: encryptionCipher,
    );
  }

  @override
  Future<void> write(String key, Map<String, dynamic> json) async {
    try {
      final box = await init();
      await box.put(_key(key), jsonEncode(json));
    } catch (e) {
      debugPrint('HiveCeZenStorage write failed ($key): $e');
    }
  }

  @override
  Future<Map<String, dynamic>?> read(String key) async {
    try {
      final box = await init();
      final raw = box.get(_key(key));
      if (raw == null) return null;
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (e) {
      debugPrint('HiveCeZenStorage read failed ($key): $e');
      await delete(key);
      return null;
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      final box = await init();
      await box.delete(_key(key));
    } catch (e) {
      debugPrint('HiveCeZenStorage delete failed ($key): $e');
    }
  }

  Future<void> clearAll() async {
    final box = await init();
    await box.clear();
  }
}
```

---

### Production Recipe 4: `FlutterSecureStorage` (Sensitive Queries Only)

> **Best Practice:** Use `SecureZenStorage` **per-query** via `ZenQueryConfig(storage: secureStorage)` for auth tokens, session profiles, or PII — not as the global cache for large feeds (iOS Keychain and Android Keystore have stricter size and throughput limits).

```dart
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:zenify/zenify.dart';

class SecureZenStorage implements ZenStorage {
  final String prefix;
  final FlutterSecureStorage _storage;

  SecureZenStorage({
    this.prefix = 'zen_secure_',
    FlutterSecureStorage? storage,
  }) : _storage = storage ??
            const FlutterSecureStorage(
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  String _key(String key) => '$prefix$key';

  @override
  Future<void> write(String key, Map<String, dynamic> json) async {
    try {
      await _storage.write(key: _key(key), value: jsonEncode(json));
    } catch (e) {
      debugPrint('SecureZenStorage write failed ($key): $e');
    }
  }

  @override
  Future<Map<String, dynamic>?> read(String key) async {
    try {
      final raw = await _storage.read(key: _key(key));
      if (raw == null) return null;
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (e) {
      debugPrint('SecureZenStorage read failed ($key): $e');
      await delete(key);
      return null;
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _storage.delete(key: _key(key));
    } catch (e) {
      debugPrint('SecureZenStorage delete failed ($key): $e');
    }
  }

  /// Clears only Zenify's secure entries (e.g., on user logout).
  Future<void> clearAll() async {
    final all = await _storage.readAll();
    for (final k in all.keys.where((k) => k.startsWith(prefix))) {
      await _storage.delete(key: k);
    }
  }
}

// Usage: attach per-query while keeping normal queries on SharedPreferences/Hive/Drift
final sessionQuery = controller.query<AuthSession>(
  queryKey: ['auth', 'session'],
  fetcher: (_) => api.fetchSession(),
  config: ZenQueryConfig(
    persist: true,
    storage: SecureZenStorage(),
    toJson: (s) => s.toJson(),
    fromJson: AuthSession.fromJson,
  ),
);
```

---

### Built-in: `InMemoryStorage` (Testing & Debug)

Zenify exports `InMemoryStorage` — a zero-dependency in-memory adapter that ships with the package:

```dart
import 'package:zenify/zenify.dart';

// Perfect for isolated tests (zero Zen.reset()):
final storage = InMemoryStorage();
final container = ZenContainer();
await container.init(storage: storage);

// Or conditionally in your app with ZenRootScope:
runApp(
  ZenRootScope(
    storage: kDebugMode ? InMemoryStorage() : SharedPreferencesStorage(),
    child: const MyApp(),
  ),
);

// Useful extras:
storage.clear();               // Wipe all entries
storage.containsKey('users');  // Check existence
storage.length;                // How many entries
```

### Initialization

Pass your `storage`, optional `mutationHandlers`, and `networkStream` directly to `ZenRootScope`. Zenify wires all three synchronously before `onInit` and `module.register` run, enabling both **Cache Persistence** and the **Mutation Queue**.

```dart
void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final networkStream = Connectivity().onConnectivityChanged.map(
    (results) => !results.contains(ConnectivityResult.none),
  );

  runApp(
    ZenRootScope(
      storage: SharedPreferencesStorage(),
      networkStream: networkStream,
      // Optional: Register Mutation Handlers (see Section 3)
      mutationHandlers: {
        'create_post': (payload) => api.createPost(payload),
      },
      child: const MyApp(),
    ),
  );
}
```

> Using the classic global facade? `await Zen.init(storage: ..., mutationHandlers: ...)` + `Zen.setNetworkStream(networkStream)` works identically on `ZenContainer.global`.

**Note:** `networkStream` expects a `Stream<bool>`:
- `true` = device is online
- `false` = device is offline

---

## 2. Persisting Queries

To allow a query to work offline, simply enable persistence in its config.

```dart
final postsQuery = ZenQuery<List<Post>>(
  queryKey: 'posts',
  fetcher: (_) => api.getPosts(),
  config: ZenQueryConfig(
    persist: true, // Only fetch if stale, otherwise hydrate from disk
    networkMode: NetworkMode.offlineFirst, // See Section 4
    toJson: (posts) => {'posts': posts.map((p) => p.toJson()).toList()},
    fromJson: (json) => (json['posts'] as List)
        .map((e) => Post.fromJson(e))
        .toList(),
  ),
);
```

**How it works:**
1. **On Start**: The query automatically loads data from disk (hydration). It updates the UI immediately.
2. **On Fetch**: When new data arrives from the network, it is automatically saved to disk.

---

## 3. Offline Mutations (The Queue)

If a user performs an action (like "Like Post" or "Create Todo") while offline, Zenify automatically queues it.

### Step 1: Add a `mutationKey`

The `mutationKey` is required to identify the mutation in the persistent queue.

```dart
final createPostMutation = ZenMutation<Post, Map<String, dynamic>>(
  mutationKey: 'create_post', // Required for queuing
  mutationFn: (data) => api.createPost(data),
  onSuccess: (post, vars, _) => print('Posted!'),
);
```

### Step 2: Register a Handler

Since we cannot save Dart functions to disk, register a handler for each key on `ZenRootScope` (or `Zen.init()` when using the global facade).

```dart
runApp(
  ZenRootScope(
    storage: MyStorage(),
    mutationHandlers: {
      // This runs when the queue replays in the background
      'create_post': (payload) async {
        await api.createPost(payload);
      },
    },
    child: const MyApp(),
  ),
);
```

### Behavior
- **Online**: The mutation runs immediately.
- **Offline**: The mutation is added to the persistent queue. The UI receives an "Idle" state (or you can show a "Pending" badge).
- **Reconnection**: When the network returns, the queue replays automatically in strict **FIFO (first-in, first-out) order**, one mutation at a time.
  - If a mutation fails during replay (e.g. a transient server error), **processing stops immediately**. The failed job stays at the head of the queue and will be retried on the next reconnect. Jobs behind it are never skipped or reordered.
  - This guarantees causal ordering for order-sensitive workloads such as chat messages, ledger entries, and multi-step transactions.
  - If a mutation key has no registered handler (e.g. the handler was removed in an app update), the job is silently dropped with a warning log so the queue does not deadlock.

---

## 3.5. Why Use Mutations? (vs Direct API Calls)

You might wonder: "Why not just call `api.createPost()` directly?" Here's why mutations are better:

### Direct API Call (Limited)
```dart
Future<void> createPost(Post post) async {
  try {
    await api.createPost(post);
    // UI doesn't update - need to manually refetch
    postsQuery.refetch();
  } catch (e) {
    // Manual error handling
  }
}
```

**Problems:**
- ❌ No loading/error state tracking
- ❌ UI doesn't update until refetch completes (slow)
- ❌ No offline support
- ❌ No optimistic updates
- ❌ Manual cache management

### With ZenMutation (Powerful)
```dart
final createPost = ZenMutation.listPut<Post>(
  queryKey: 'posts',
  mutationFn: (post) => api.createPost(post),
);

// Use it
createPost.mutate(newPost);
```

**Benefits:**
- ✅ **Automatic loading state**: `mutation.isLoading.value`
- ✅ **Automatic error handling**: `mutation.error.value`
- ✅ **Optimistic updates**: UI updates instantly
- ✅ **Automatic rollback**: Reverts on error
- ✅ **Offline queueing**: Works offline, syncs later
- ✅ **Cache updates**: Automatically updates queries
- ✅ **Reactive UI**: Widgets rebuild automatically

**Use mutations for all CRUD operations on displayed data.** Use direct API calls only for fire-and-forget operations (analytics, logging, etc.).

---

## 3.6. Optimistic Updates (Instant Feedback)

To provide the best offline experience, update your UI immediately before the server responds.

### Easy Way: Use Helpers (Recommended)

Zenify provides helpers for common optimistic update patterns:

**Add to list:**
```dart
final createPost = ZenMutation.listPut<Post>(
  queryKey: 'posts',
  mutationKey: 'create_post',
  mutationFn: (post) => api.createPost(post),
);
```

**Update in list:**
```dart
final updatePost = ZenMutation.listSet<Post>(
  queryKey: 'posts',
  mutationKey: 'update_post',
  mutationFn: (post) => api.updatePost(post),
  where: (item, updated) => item.id == updated.id,
);
```

**Remove from list:**
```dart
final deletePost = ZenMutation.listRemove<Post>(
  queryKey: 'posts',
  mutationKey: 'delete_post',
  mutationFn: (post) => api.deletePost(post.id),
  where: (item, toRemove) => item.id == toRemove.id,
);
```

**Single value operations:**
```dart
// Create/Update
final updateUser = ZenMutation.set<User>(
  queryKey: 'current_user',
  mutationKey: 'update_user',
  mutationFn: (user) => api.updateUser(user),
);

// Delete
final logout = ZenMutation.remove(
  queryKey: 'current_user',
  mutationKey: 'logout',
  mutationFn: () => api.logout(),
);
```

**Optional callbacks:**

All helpers support optional `onSuccess` and `onError` callbacks for custom logic:

```dart
final createPost = ZenMutation.listPut<Post>(
  queryKey: 'posts',
  mutationKey: 'create_post',
  mutationFn: (post) => api.createPost(post),
  onSuccess: (data, item, context) {
    // Custom success logic
    logger.info('Post created successfully');
    analytics.logEvent('post_created');
  },
  onError: (error, item) {
    // Custom error handling (rollback is automatic)
    logger.error('Failed to create post', error);
    analytics.logError('post_creation_failed', error);
  },
);
```

**Note:** Rollback happens automatically on error, even without `onError`. The callbacks are purely for additional custom logic.

### Advanced: Manual Control

For complex scenarios (updating multiple queries, custom rollback logic):

```dart
final createPost = ZenMutation<Post, Post>(
  mutationKey: 'create_post',
  mutationFn: (post) => api.createPost(post),
  onMutate: (newPost) async {
    // Update multiple queries
    Zen.queryCache.setQueryData<List<Post>>(
      'feed',
      (oldData) => [newPost, ...(oldData ?? [])],
    );
    Zen.queryCache.setQueryData<List<Post>>(
      'trending',
      (oldData) => [newPost, ...(oldData ?? [])],
    );
     
    return oldData; // Save for rollback
  },
  onError: (error, vars, context) {
    // Custom rollback logic
    if (context != null) {
      Zen.queryCache.setQueryData('feed', (_) => context);
    }
  }
);
```

**When to use helpers vs manual:**
- ✅ **Use helpers** for standard CRUD operations (95% of cases)
- ⚙️ **Use manual** for multi-query updates or complex rollback logic

Using optimistic updates, users see changes immediately, even offline. Mutations are queued and sync when back online.

### Offline Queued Status (`ZenMutationStatus.queued`) & Dead-Letter Queue (v2.5.0+)

When a keyed mutation runs while offline, it transitions to `ZenMutationStatus.queued` (`mutation.isQueued == true`, `isLoading == false`, `error == null`). You can render a dedicated offline state in `.when()`:

```dart
savePost.when(
  idle: () => const Text('Save'),
  loading: () => const ZenLoadingIndicator(size: 18),
  queued: () => const Text('Saved offline — will sync when online'),
  success: (_) => const Text('Saved'),
  error: (e) => Text('Failed: $e'),
);
```

To prevent a permanent `4xx` / validation failure from blocking subsequent FIFO jobs forever, `ZenMutationQueue` supports bounded retries and a persisted dead-letter queue (default `maxRetries: 3`):

```dart
ZenMutationQueue.instance.configure(
  maxRetries: 3,
  shouldRetry: (error) => error is! ValidationException,
  onDeadLetter: (job, error) {
    logger.warning('Mutation ${job.mutationKey} dead-lettered: $error');
  },
);

// Inspect, retry, or clear permanently failed jobs
final failed = ZenMutationQueue.instance.deadLetterJobs;
ZenMutationQueue.instance.retryDeadLetter(failed.first.id);
ZenMutationQueue.instance.clearDeadLetters();
```

---

## 4. Network Modes

Control precisely how your queries behave offline.

```dart
ZenQueryConfig(
  // Standard behavior. Pauses if offline.
  networkMode: NetworkMode.online, 
  
  // Best for mobile. Tries cache first, then waits for network.
  networkMode: NetworkMode.offlineFirst,
  
  // Useful for localhost development (ignores network status)
  networkMode: NetworkMode.always,
)
```

> **Tip (v1.10.3+):** Pair any `NetworkMode` with `retryWhenOnline: true` to make queries that fail mid-retry automatically pause instead of entering `error` state, then self-heal when connectivity returns:
> ```dart
> ZenQueryConfig(
>   networkMode: NetworkMode.always, // run even offline (e.g. for testing/LAN)
>   retryCount: 3,
>   retryWhenOnline: true, // pause on exhaustion if offline, auto-retry on reconnect
> )
> ```
> See [Network-Aware Retry Pausing](zen_query_guide.md#network-aware-retry-pausing-v1103) in the ZenQuery Guide for full details.

---

## 5. Structural Sharing (Performance)

**New in v1.6.0**: Zenify automatically performs deep equality checks on data. 

If your backend sends the *exact same JSON* as before, Zenify preserves the old object reference. This prevents generic `ZenQueryBuilder`s from rebuilding, saving battery and eliminating UI flicker.


**Zero configuration required.** It just works.

---

## 6. Supported Query Types

| Query Type | Offline Support | Notes |
|---|---|---|
| **ZenQuery** | ✅ Full | Automatically hydrates data and restores state. |
| **ZenInfiniteQuery** | ✅ Full | Restores all loaded pages and recalculates pagination cursors. |
| **ZenMutation** | ✅ Full | Queues mutations and replays them when online. |
| **ZenStreamQuery** | ❌ None | Streams are ephemeral/real-time and typically do not need persistence. |
