<div align="center">
  <h1>Zenify</h1>
  <p><em>Simple reactive state, scoped dependency injection, and built-in API caching for Flutter.</em></p>
  <p><b>No code generation • Zero dependencies • Automatic cleanup</b></p>
</div>

[![pub package](https://img.shields.io/pub/v/zenify.svg)](https://pub.dev/packages/zenify)
[![likes](https://img.shields.io/pub/likes/zenify?logo=dart)](https://pub.dev/packages/zenify/score)
[![pub points](https://img.shields.io/pub/points/zenify?logo=dart)](https://pub.dev/packages/zenify/score)
[![codecov](https://codecov.io/gh/sdegenaar/zenify/branch/main/graph/badge.svg)](https://codecov.io/gh/sdegenaar/zenify)
[![license: MIT](https://img.shields.io/badge/license-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

Write a controller, show its state, and let Zenify handle the lifecycle. When you need more, dependency injection, API caching, and offline sync are built right in — scaling cleanly to isolated scopes and effortless test overrides without a rewrite.

```dart
class CounterController extends ZenController {
  final count = 0.obs();
  void increment() => count.value++;
}

// No init, no modules, no router required:
void main() => runApp(
      MaterialApp(
        home: ZenProvider.create<CounterController>(
          create: () => CounterController(),
          child: const CounterPage(),
        ),
      ),
    );

class CounterPage extends ZenView<CounterController> {
  const CounterPage({super.key});

  @override
  Widget build(BuildContext context, CounterController c) {
    return Scaffold(
      body: Center(
        child: ZenObserver(() => Text('${c.count.value}')),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: c.increment,
        child: const Icon(Icons.add),
      ),
    );
  }
}
```

That's the whole app. The controller is created when the page appears and **disposed automatically** when it leaves the tree.

---

## 🎯 The Problem

Every Flutter developer has written this. Probably many times:

```dart
// The async state boilerplate tax — paid on every API call, in every app
bool _isLoading = false;
String? _error;
User? _data;

Future<void> loadUser() async {
  setState(() => _isLoading = true);
  try {
    _data = await api.getUser(id);
    _error = null;
  } catch (e) {
    _error = e.toString();
  } finally {
    setState(() => _isLoading = false);
  }
}

// And if two widgets need the same data? Two separate API calls.
// And if the user goes offline? Blank screen.
// And if the data is stale? Manual cache invalidation logic.
// And if you navigate away and back? Fetch it all over again.
```

Now here's the same thing with Zenify:

```dart
ZenQueryConsumer<User>(
  queryKey: 'user:$id',
  fetcher: (_) => api.getUser(id),
  data: (user) => UserProfile(user),
  loading: () => const CircularProgressIndicator(),
  error: (e, retry) => ErrorView(e, onRetry: retry),
);
```

**Automatic caching. Deduplication. Background refetch. Stale-while-revalidate. Offline resilience. All built in.**

This is what TanStack Query brought to the web. Zenify brings it to Flutter — natively, without code generation, integrated directly into the framework's DI and reactivity system.

---

## 🚀 Quick Start (30 seconds)

### 1. Install

```yaml
dependencies:
  zenify: ^3.1.0
```

### 2. Add reactive state to a screen

The counter at the top of this page is a complete app — paste it into a new Flutter project with `import 'package:flutter/material.dart';` and `import 'package:zenify/zenify.dart';`. No `Zen.init()`, no modules, and no root wrapper required:

1. **`ZenProvider.create<CounterController>`** creates the controller and disposes it automatically when the widget unmounts.
2. **`ZenView<CounterController>`** hands the controller directly into `build()` — zero lookup code.
3. **`ZenObserver`** rebuilds only the widgets that read `.value`.

[See complete counter example →](https://github.com/sdegenaar/zenify/blob/main/example/lib/demos/01_counter/counter_demo.dart)

### 3. Share cached server state from a controller

For inline reads, use `ZenQueryConsumer` (above). When multiple widgets or actions share a query, declare it right on your controller — it is cached, deduplicated, and auto-disposed with the controller:

```dart
class UserController extends ZenController {
  late final userQuery = query<User>(
    queryKey: ['user', 42],
    fetcher: (_) => api.getUser(42),
  );
}

// Inside ZenView<UserController>.build(context, controller):
return controller.userQuery.when(
  data: (user) => Text('Hello ${user.name}'),
  loading: () => const CircularProgressIndicator(),
  error: (e, retry) => ElevatedButton(onPressed: retry, child: const Text('Retry')),
);
```

### As your app grows

Everything above works with zero setup. When your app needs more structure, adopt each piece incrementally:

| When you need… | Reach for | Learn more |
|---|---|---|
| App-wide services & isolated widget trees / tests | `ZenRootScope(modules: [AppModule()], child: ...)` | [Scopes](#-understanding-scopes-the-foundation) |
| A feature with several controllers & shared deps | `ZenRoute(moduleBuilder: ..., page: ...)` | [Hierarchical Scopes Guide](https://github.com/sdegenaar/zenify/blob/main/doc/hierarchical_scopes_guide.md) |
| Fake dependencies in parallel widget tests | `ZenOverride.value<Api>(FakeApi())` | [Testing](#-testing) |
| Toasts, dialogs, or navigation on state changes | `ZenListener` / `ZenSelector` | [Reactivity](#6-zero-boilerplate-reactivity-zenobserver-zenlistener-zenselector) |

> **Upgrading or migrating?** [V2 → V3.0.0 Migration Guide](https://github.com/sdegenaar/zenify/blob/main/doc/migration_v3_0_0.md) · [GetX Migration Guide](https://github.com/sdegenaar/zenify/blob/main/doc/migration_guide.md) · [V1 → V2 Migration Guide](https://github.com/sdegenaar/zenify/blob/main/doc/migration_v2_0_0.md)

---

## 🏗️ Understanding Scopes (The Foundation)

Cleaning up after yourself is the other half of state management — the manual lifecycle tax:

```dart
// Without scoped DI — every feature carries this burden
class _ProfilePageState extends State<ProfilePage> {
  late final ProfileController _controller;
  late final UserRepository _repo;
  late final ProfileImageService _imageService;

  @override
  void initState() {
    super.initState();
    _controller = ProfileController();
    _repo = UserRepository(apiClient);
    _imageService = ProfileImageService(apiClient);
  }

  @override
  void dispose() {
    _controller.dispose(); // ← easy to forget
    _repo.dispose();       // ← easy to forget
    _imageService.dispose(); // ← easy to forget
    super.dispose();
    // Add a fourth dependency tomorrow? Add another dispose() call.
    // Forget one? Silent memory leak. Good luck finding it in production.
  }
}
```

Now here's the same thing with Zenify:

```dart
class ProfileModule extends ZenModule {
  @override
  void register(ZenScope scope) {
    final api = scope.find<ApiClient>(); // resolved from parent scope (non-nullable)
    scope.putLazy<UserRepository>(() => UserRepository(api));
    scope.putLazy<ProfileImageService>(() => ProfileImageService(api));
    scope.put<ProfileController>(ProfileController());
  }
}

ZenRoute(moduleBuilder: () => ProfileModule(), page: const ProfilePage())
// Navigate away → scope disposed → all three objects cleaned up. Automatically.
// Navigate back → fresh scope, fresh controllers, fresh state. Always.
```

**One `ZenRoute`. Zero `dispose()` calls. Zero memory leaks. Zero stale state.**

This is what hierarchical scoped DI means in practice. Zenify organizes dependencies into **three levels** with automatic lifecycle management. When a scope is destroyed, all its children are automatically cleaned up — the cascade is built in.

```mermaid
flowchart TD
    classDef root fill:#1A237E,stroke:#3949AB,stroke-width:2px,color:#fff
    classDef module fill:#004D40,stroke:#00897B,stroke-width:2px,color:#fff
    classDef page fill:#3E2723,stroke:#6D4C41,stroke-width:2px,color:#fff

    A["🌐 ZenRootScope / RootScope<br>(App Lifetime)"]:::root

    subgraph Feature_A [Module Scope]
        B["📦 AuthModule<br>(Feature Lifetime)"]:::module
        C["📄 LoginPage<br>(Page Lifetime)"]:::page
        D["📄 RegisterPage<br>(Page Lifetime)"]:::page
    end

    subgraph Feature_B [Module Scope]
        E["📦 CartModule<br>(Feature Lifetime)"]:::module
        F["📄 CheckoutPage<br>(Page Lifetime)"]:::page
    end

    A -->|"scope.find()"| B
    A -->|"scope.find()"| E
    B --> C
    B --> D
    E --> F

    note["♻️ Auto-disposed when<br>navigating away"]
    B -.- note
    E -.- note
```

### The Three Scope Levels

**RootScope (Container Root — App Lifetime)**
- Services like `AuthService`, `CartService`, `ThemeService` owned by `ZenRootScope`
- Lives for the entire container/app session (disposed cleanly on unmount in tests)
- Access in widgets via `context.findInScope<CartService>()` / `CartService.of(context)`, or in modules/controllers via `scope.find<T>()` / `container.find<T>()` (`Zen.find<T>()` / `.to` work when using the classic global `Zen.init()` facade)

**Module Scope (Feature — Feature Lifetime)**
- Controllers shared across feature pages
- Auto-dispose when leaving feature
- Example: HR feature with `CompanyController` → `DepartmentController` → `EmployeeController`

**Page Scope (Page — Page Lifetime)**
- Page-specific controllers
- Auto-dispose when page pops
- Example: `LoginController`, `ProfileFormController`

### When to Use What

| Scope | Use For | Lifetime |
|-------|---------|----------|
| **RootScope** | Needed across entire app | App session |
| **Module Scope** | Needed across a feature | Feature navigation |
| **Page Scope** | Needed on one page | Single page |

[Learn more about hierarchical scopes →](https://github.com/sdegenaar/zenify/blob/main/doc/hierarchical_scopes_guide.md)

---

## 🏛️ Built for Production — Works the Way Flutter Works

Starts simple, scales without compromises. Every engineering guarantee senior Flutter teams care about is built into the core:

- **Instantiable `ZenContainer` isolation:** Root scopes, child scopes, `ZenQueryCache`, `ZenMutationQueue`, lifecycle observers, and fetch/mutation counters live on an instantiable `ZenContainer` bound via `ZenRootScope`. Mount side-by-side app trees or run parallel widget tests with **zero global singletons** and **zero `Zen.reset()`**. *(Existing `Zen.*` calls still work cleanly as a thin facade over `ZenContainer.global`.)*
- **Widget-tree DI & automatic disposal:** `ZenRoute` and `ZenProvider` resolve dependencies via Flutter's native `InheritedWidget` tree and dispose modules, controllers, workers, and scoped queries on `State.dispose()` — no custom `MaterialApp` or router lock-in.
- **Declarative overrides & observability:** Swap root or deep route dependencies in tests with `ZenOverride.value` / `.lazy` without editing production modules, and forward scope, query, stream, and mutation errors to Crashlytics or Sentry from one `ZenContainerObserver`.
- **Native `ValueNotifier` reactivity:** `.obs()`, lazy glitch-free `RxComputed`, `Rx.batch()`, `ZenObserver`, `ZenListener`, and `ZenSelector` build directly on Flutter's `ValueNotifier` / `ValueListenable` — **zero third-party dependencies**, **zero `material.dart` imports**, and **100% line coverage** enforced in CI.
- **Self-diagnosing mistakes:** In debug mode, `ZenDependencyNotFoundException` automatically detects split-brain lookups between `ZenContainer.global` (`Zen.find` / `.to`) and active `ZenRootScope` containers and prints the exact container name and fix.

---

## 🔥 Core Features

### 1. Isolated Containers, Overrides & Observers (New in v3.0)

Wrap your app (or widget test) in `ZenRootScope` to bind an isolated `ZenContainer` into the tree. Every scope, query cache, offline mutation queue, and active counter stays completely private to that tree.

```dart
// Production root — owned container auto-disposed on unmount
runApp(
  ZenRootScope(
    storage: SharedPreferencesStorage(),
    modules: [AppModule()],
    observers: [TelemetryObserver()],
    child: const MyApp(),
  ),
);

// Borrowed external container — survives widget unmount/remount (never auto-disposed)
ZenRootScope.value(
  container: sharedContainer,
  child: const EmbeddedFeature(),
);
```

**Global error & lifecycle telemetry in one class** (`ZenContainerObserver` — isolated so observer bugs never crash your app):

```dart
class TelemetryObserver extends ZenContainerObserver {
  @override
  void onQueryError(ZenQuery query, Object error, StackTrace stack) {
    crashlytics.recordError(error, stack, reason: 'Query ${query.queryKey}');
  }

  @override
  void onStreamQueryError(ZenStreamQuery query, Object error, StackTrace stack) {
    crashlytics.recordError(error, stack, reason: 'Stream ${query.queryKey}');
  }

  @override
  void onMutationError(ZenMutation mutation, Object error, StackTrace stack) {
    crashlytics.recordError(error, stack, reason: 'Mutation ${mutation.mutationKey}');
  }
}
```

**Declarative overrides for tests & feature flags** — intercept both root services and dependencies registered inside nested `ZenRoute` / `ZenProvider.create` / `ZenProvider.scoped` modules without touching production code:

```dart
ZenRootScope(
  modules: [AppModule()],
  overrides: [
    ZenOverride.value<ApiClient>(FakeApiClient()),
    ZenOverride.lazy<PaymentGateway>(() => FakePaymentGateway()),
    ZenOverride.scoped<AuthRepo>((s) => FakeAuthRepo(api: s.find<ApiClient>())),
  ],
  child: const MyApp(),
)
```

### 2. Smart Async State (ZenQuery)

React Query patterns built on the reactive system. Say goodbye to manual `isLoading` flags.

```mermaid
sequenceDiagram
    participant UI as ZenQueryBuilder
    participant Cache as ZenQuery Cache
    participant API as Network / DB

    UI->>Cache: 1. Request 'user:123'
    alt Cache is Fresh
        Cache-->>UI: 2. Return cached data immediately
    else Cache is Stale
        Cache-->>UI: 2. Return stale data instantly
        Cache->>API: 3. Fetch fresh data in background
        API-->>Cache: 4. New data arrives
        Cache-->>UI: 5. UI reactively updates
    else Cache is Empty
        Cache-->>UI: 2. Yield 'loading' state
        Cache->>API: 3. Fetch data
        API-->>Cache: 4. Data arrives
        Cache-->>UI: 5. Yield 'data' state
    end
```

**Path A — Inline (no controller needed):**
```dart
ZenQueryConsumer<User>(
  queryKey: 'user:123',
  fetcher: (_) => api.getUser(123),
  data: (user) => UserProfile(user),
  loading: () => const CircularProgressIndicator(),
  error: (error, retry) => ErrorView(error, onRetry: retry),
);
```

**Path B — Shared (query in controller, multiple widgets read it):**
```dart
class UserController extends ZenController {
  // Auto-disposed with controller — even as a `late final` field
  late final userQuery = query<User>(
    queryKey: ['user', 123],
    fetcher: (_) => api.getUser(123),
    config: const ZenQueryConfig(staleTime: Duration(minutes: 5)),
  );
}

ZenQueryBuilder<User>(
  query: controller.userQuery,
  builder: (context, user) => UserProfile(user),
  loading: () => const ZenLoadingIndicator(),
  error: (error, retry) => ErrorView(error, onRetry: retry),
);
```

**What you get for free:**
- ✅ Automatic caching with true partial-override `ZenQueryClient` defaults
- ✅ Smart deduplication (same key = one request)
- ✅ Background refetch on focus/reconnect
- ✅ Stale-while-revalidate
- ✅ Optimistic updates with rollback, `ZenMutationStatus.queued`, and dead-letter offline queue
- ✅ Infinite scroll pagination with `maxPages` bounds, retry, and offline pause
- ✅ Real-time `ZenStreamQuery` with `Object` keys, cache mirroring & DevTools visibility
- ✅ Tag & wildcard group invalidation
- ✅ `container.isFetching`, `container.isMutating` & `container.isMutatingKey(key)` hooks (plus global `Zen.*` facade)
- ✅ Imperative `ensureQueryData<T>` & `fetchQuery<T>` for router guards, deep links, and preloading
- ✅ `ZenQueryFilter` — declarative batch ops (`setQueriesData`, `cancelQueries`, `resetQueries`, `removeQueries`, `invalidateQueries`, `refetchQueries`)

[See ZenQuery Guide →](https://github.com/sdegenaar/zenify/blob/main/doc/zen_query_guide.md) · [QueryClient Defaults →](https://github.com/sdegenaar/zenify/blob/main/doc/query_client_pattern.md)

### 3. Offline-First Resilience

Offline support isn't a plugin you add. It's how Zenify's query engine is architected. Queries return stale data from disk instantly while fetching fresh data in the background. Mutations that fail when offline are queued, persisted, and automatically replayed when the connection returns.

```dart
class PostsController extends ZenController {
  // Persisted to disk (survives restarts) and bound to this controller's container
  late final postsQuery = query<List<Post>>(
    queryKey: 'posts',
    fetcher: (_) => api.getPosts(),
    config: ZenQueryConfig(
      persist: true,
      networkMode: NetworkMode.offlineFirst,
      toJson: (posts) => {'posts': posts.map((p) => p.toJson()).toList()},
      fromJson: (json) =>
          (json['posts'] as List).map((e) => Post.fromJson(e)).toList(),
    ),
  );

  // Queued when offline, replayed in FIFO order when connectivity returns
  late final createPost = mutation<Post, Post>(
    mutationKey: 'create_post',
    mutationFn: (post) => api.createPost(post),
  );
}

// The queue is persisted, so register a replay handler per mutationKey:
ZenRootScope(
  storage: SharedPreferencesStorage(),
  mutationHandlers: {
    'create_post': (payload) => api.createPost(Post.fromJson(payload)),
  },
  child: const MyApp(),
)
```

**Key capabilities:**
- **Storage agnostic** — Hive, SharedPreferences, SQLite, or any `ZenStorage` implementation
- **Mutation queue** — Actions queued and auto-replayed on reconnect
- **Optimistic updates** — Update UI immediately, sync later
- **Network modes** — Control how queries behave offline (`offlineFirst`, `online`, `always`)

[See Offline Guide →](https://github.com/sdegenaar/zenify/blob/main/doc/offline_guide.md)

### 4. ZenView — Pages, Screens & Widgets

By extending `ZenView<T>`, the controller is injected directly into `build()`. No lookup code and no wrapper widgets: the controller arrives as a typed parameter — see the [Quick Start](#-quick-start-30-seconds) above for the full Register → Consume → React pattern.

**React** — pick your reactivity tool:

```dart
// Rx<T> values — auto-rebuilds on change:
ZenObserver(() => Text('${controller.count.value}'))

// Manual update() calls — selective rebuilds:
ZenUpdater<CartController>(
  builder: (ctx, ctrl) => CartBadge(count: ctrl.itemCount),
)

// Async/API state — declarative:
controller.productsQuery.when(
  data: (products) => ProductList(products: products),
  loading: () => const CircularProgressIndicator(),
  error: (e, retry) => ErrorView(e, onRetry: retry),
)
```

**Which pattern for which situation?**

| Situation | Pattern |
|---|---|
| App-level services (auth, analytics, database) | `ZenRootScope(modules: [AppModule()], child: ...)` at startup |
| Route with multiple dependencies | `ZenRoute(moduleBuilder: () => FeatureModule(), page: ...)` |
| Single route controller (no parent deps) | `ZenProvider.create<T>(create: () => T(), child: ...)` |
| Single route controller (needs parent deps) | `ZenProvider.scoped<T>(create: (scope) => T(scope.find()), child: ...)` |
| Classic global singleton (incremental/prototyping) | `Zen.put<T>(...)` after `Zen.init()` |

### 5. Hierarchical DI with Auto-Cleanup

Organize dependencies naturally with **feature-based modules** and parent-child scopes.

```dart
// App-level services (persistent)
class AppModule extends ZenModule {
  @override
  void register(ZenScope scope) {
    scope.put<AuthService>(AuthService(), isPermanent: true);
    scope.put<DatabaseService>(DatabaseService(), isPermanent: true);
  }
}

// Feature-level controllers (auto-disposed on navigation)
class UserModule extends ZenModule {
  @override
  void register(ZenScope scope) {
    final db = scope.find<DatabaseService>();
    scope.putLazy<UserRepository>(() => UserRepository(db));
    scope.putLazy<UserController>(() => UserController());
  }
}

// Use with any router — it's just a widget
ZenRoute(
  moduleBuilder: () => UserModule(),
  page: const UserPage(),
)
```

**Core API** (available on `scope.*`, `container.*`, and the global `Zen.*` facade):
- `put<T>()` — Register an instance (`ZenService` is auto-permanent)
- `find<T>()` — Retrieve non-nullable `T` (throws `ZenDependencyNotFoundException` if missing, with automatic cross-container debug hints)
- `findOrNull<T>()` — Retrieve nullable `T?` (returns `null` if missing)
- `exists<T>()` — Check existence without instantiating lazy factories
- `delete<T>()` — Remove from scope
- `putLazy<T>()` — Register a lazy factory

**Works with:** GoRouter, AutoRoute, Navigator 2.0, any router.

[See Hierarchical Scopes Guide →](https://github.com/sdegenaar/zenify/blob/main/doc/hierarchical_scopes_guide.md)

### 6. Zero-Boilerplate Reactivity (`ZenObserver`, `ZenListener`, `ZenSelector`)

Reactive system built directly on Flutter's `ValueNotifier` — works natively with `Rx<T>`, `RxComputed<T>`, `query.data`, `query.status`, or any Flutter `ValueListenable<T>`.

```dart
class TodoController extends ZenController {
  final todos = <Todo>[].obs();
  final filter = Filter.all.obs();

  // Lazy, push-pull derived state (recomputes once per Rx.batch())
  late final activeCount = obsComputed(() => todos.where((t) => !t.done).length);

  void addTodo(String title) => todos.add(Todo(title));
}

// 1. ZenObserver — auto-tracks every Rx accessed inside the builder
ZenObserver(() => Text('${controller.activeCount.value} remaining'))

// 2. ZenListener / ZenMultiListener — one-off UI side effects with BuildContext, ZERO child rebuilds
ZenListener<String?>(
  listen: controller.errorMessage,
  listenWhen: (prev, curr) => curr != null && curr != prev,
  listener: (context, message) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message!)),
  ),
  child: const TodoBody(), // never rebuilt when errorMessage changes
)

// 3. ZenSelector — rebuilds strictly when the selected slice changes
ZenSelector<UserProfile, String>(
  rx: controller.profile,
  selector: (profile) => profile.displayName,
  builder: (context, name) => Text(name),
)
```

**For manual/selective rebuilds**, use `ZenUpdater`:

```dart
// Controller:
controller.update(['counter']); // Only notifies 'counter' listeners

// Widget:
ZenUpdater<CounterController>(
  id: 'counter',
  builder: (context, ctrl) => Text('${ctrl.count}'),
)
```

[See Reactive Core Guide →](https://github.com/sdegenaar/zenify/blob/main/doc/reactive_core_guide.md)

---

## 💡 Common Patterns

### App-Wide Services (`of(context)` vs. `.to`) & Container Status

Inside `ZenRootScope` apps, services live in that tree's `ZenContainer` — **not** `ZenContainer.global`. Expose `of(BuildContext context)` for widgets (and inject or call `container.find<T>()` in controllers); keep `.to` only when using the classic global `Zen.init()` facade.

```dart
class CartService extends ZenService {
  static CartService of(BuildContext context) =>
      context.findInScope<CartService>();

  final items = <CartItem>[].obs();
  void addToCart(Product product) => items.add(CartItem.fromProduct(product));
}

// App-wide loading indicator — reads this ZenRootScope's active fetches/mutations
final container = context.zenContainerRequired;
ZenObserver(() => container.isFetching
    ? const LinearProgressIndicator()
    : const SizedBox.shrink());
```

> **Rule of thumb:** Page controller → `ZenProvider.create` / `ZenProvider.scoped` + `ZenView`. App-wide state → `ZenRootScope` + `of(context)` + `ZenObserver`.
> For infinite scroll, real-time streams, optimistic mutations, and theme/auth controllers, see [State Management Patterns →](https://github.com/sdegenaar/zenify/blob/main/doc/state_management_patterns.md) and the [ZenQuery Guide →](https://github.com/sdegenaar/zenify/blob/main/doc/zen_query_guide.md).

---

## 📱 Widget Quick Reference

| Widget | Use When | Rebuilds On |
|--------|----------|-------------|
| **ZenRootScope** | Root container boundary for an app or widget test (`.value` for borrowed) | Container swap only |
| **ZenProvider** | Scoped module or single controller (`.create` / `.scoped`) | Scope swap only |
| **ZenRoute** | Need module/scope per route with optional loading/error UI | Route navigation |
| **ZenView** | Building pages with controllers | Controller injected into `build()` |
| **ZenObserver** | Fine-grained reactive updates | `.obs()` value changes |
| **ZenListener / ZenMultiListener** | One-off UI side effects (toasts, dialogs, navigation) with `listenWhen` | **Never rebuilds `child`** |
| **ZenSelector** | Watching a derived slice of immutable state (optional custom `equals`) | Selected slice changes only |
| **ZenUpdater** | Manual control over rebuild timing | `controller.update()` call |
| **ZenConsumer** | Access a controller, no rebuild | Never (manual) |
| **ZenQueryConsumer** | Fetch data inline, no controller needed | Query state changes |
| **ZenQueryBuilder** | Shared query instance across widgets | Query state changes |
| **ZenStreamQueryBuilder** | Real-time data streams | Stream events |
| **ZenEffectBuilder** | Async operations with loading/error states | Effect state changes |

**90% of the time, you'll use:** `ZenRootScope` at root · `ZenView` for pages · `ZenObserver` / `ZenListener` / `ZenSelector` for UI · `ZenQueryConsumer` / `ZenQueryBuilder` for async data.

---

## 🧪 Testing

Built for zero-boilerplate, parallel-safe testing from the ground up — **no `Zen.reset()` required**:

```dart
void main() {
  testWidgets('isolated widget test with declarative overrides', (tester) async {
    await tester.pumpWidget(
      ZenRootScope(
        modules: [AppModule()],
        overrides: [
          ZenOverride.value<ApiClient>(FakeApiClient()),
          ZenOverride.lazy<PaymentGateway>(() => FakePaymentGateway()),
        ],
        child: const MyApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Mocked Data'), findsOneWidget);
  });

  test('isolated pure-Dart container test', () async {
    final container = ZenContainer(
      overrides: [ZenOverride.value<ApiClient>(FakeApiClient())],
    );
    addTearDown(container.dispose);

    container.queryCache.setStorage(InMemoryStorage()); // built-in, zero deps
    final q = ZenQuery<String>(
      queryKey: 'test',
      container: container,
      fetcher: (_) async => 'hello',
      config: ZenQueryConfig(
        persist: true,
        toJson: (s) => {'v': s},
        fromJson: (j) => j['v'] as String,
      ),
    );
    await q.fetch();
    expect(q.data.value, 'hello');
  });
}
```

[See complete testing guide →](https://github.com/sdegenaar/zenify/blob/main/doc/testing_guide.md)

---

## ⬆️ Upgrading to v3.0.0

Existing `Zen.*` apps (`Zen.init()`, `Zen.put()`, `Zen.find()`) keep working via `ZenContainer.global` so you can adopt `ZenRootScope` incrementally. Only three targeted breaking changes apply:

| Change in v3.0.0 | Before (v2.x) | After (v3.0.0) |
|---|---|---|
| **Non-nullable `scope.find<T>()`** | `scope.find<Api>()!` / `scope.find<Opt>()` | `scope.find<Api>()` / `scope.findOrNull<Opt>()` |
| **Typed environment config** | `ZenConfig.applyEnvironment('prod')` | `ZenConfig.applyEnvironment(ZenEnvironment.production)` |
| **Pruned `v2.6.0` deprecations** | `ZenConfig.strictMode`, `ZenSubscription`, `RxResult`, `RxLogger`, `try*` | Direct methods with `try`/`catch`, `ZenWorker`, `ZenLogger` |

- [V3.0.0 Migration Guide (with one-line scan command & `ZenRootScope` checklist) →](https://github.com/sdegenaar/zenify/blob/main/doc/migration_v3_0_0.md)
- [Coming from GetX? Migration Guide →](https://github.com/sdegenaar/zenify/blob/main/doc/migration_guide.md)
- [Upgrading from V1? V2 Migration Guide →](https://github.com/sdegenaar/zenify/blob/main/doc/migration_v2_0_0.md)

---

## 🔍 Flutter DevTools Extension

Zenify has a separate DevTools extension package for real-time inspection and debugging.

### Quick Setup

```yaml
dev_dependencies:
  zenify_devtools_extension: ^3.0.0
```

```dart
void main() {
  runApp(
    const ZenRootScope(
      registerDevTools: true, // registers extensions automatically (multi-container aware)
      child: MyApp(),
    ),
  );
}
```

**Real-Time Inspector (`v3.0` Multi-Container Aware):**
- **Container Switcher & Overrides** — Inspect active `ZenRootScope` / `ZenContainer` instances, filter views per container, and spot active vs. unused `ZenOverride`s
- **Scopes** — Visualize your 3-tier DI hierarchy (`RootScope`, modules, pages)
- **Query Cache** — Monitor, refetch, cancel, reset, and batch-invalidate queries
- **Mutations** — Track active mutations and inspect/replay the offline mutation queue
- **Metrics** — Live scope, controller, service, query, and mutation counters

[Learn more →](https://pub.dev/packages/zenify_devtools_extension)

---

## 📚 Complete Documentation

### Core Guides
- [Reactive Core Guide](https://github.com/sdegenaar/zenify/blob/main/doc/reactive_core_guide.md)
- [ZenQuery Guide](https://github.com/sdegenaar/zenify/blob/main/doc/zen_query_guide.md)
- [QueryClient Defaults](https://github.com/sdegenaar/zenify/blob/main/doc/query_client_pattern.md)
- [Offline-First Guide](https://github.com/sdegenaar/zenify/blob/main/doc/offline_guide.md)
- [Effects Guide](https://github.com/sdegenaar/zenify/blob/main/doc/effects_usage_guide.md)
- [Hierarchical Scopes](https://github.com/sdegenaar/zenify/blob/main/doc/hierarchical_scopes_guide.md)
- [State Management Patterns](https://github.com/sdegenaar/zenify/blob/main/doc/state_management_patterns.md)
- [Testing Guide](https://github.com/sdegenaar/zenify/blob/main/doc/testing_guide.md)
- [GoRouter Integration](https://github.com/sdegenaar/zenify/blob/main/doc/gorouter_guide.md)
- [V3.0.0 Migration Guide](https://github.com/sdegenaar/zenify/blob/main/doc/migration_v3_0_0.md)
- [GetX Migration Guide](https://github.com/sdegenaar/zenify/blob/main/doc/migration_guide.md)

### Demos & Showcase
Run the unified showcase application (`cd example && flutter run`) or explore individual demo directories:
- [Interactive Showcase](https://github.com/sdegenaar/zenify/blob/main/example/lib/main.dart) — All features in a runnable gallery
- [01 Counter](https://github.com/sdegenaar/zenify/tree/main/example/lib/demos/01_counter) — Simple reactive 3-step pattern
- [02 Reactivity](https://github.com/sdegenaar/zenify/tree/main/example/lib/demos/02_reactivity) — Observable values, `ZenObserver`, `ZenListener`, `ZenSelector` (with live rebuild counters), and Workers
- [03 Effects](https://github.com/sdegenaar/zenify/tree/main/example/lib/demos/03_effects) — ZenEffects async lifecycle management
- [04 Scopes & DI](https://github.com/sdegenaar/zenify/tree/main/example/lib/demos/04_scopes_and_di) — Side-by-side `ZenRootScope` isolation (`ZenOverride.value`, `ZenRootScope.value`, live `ZenContainerObserver` feed), GoRouter `ShellRoute`, and Navigator DI
- [05 ZenQuery](https://github.com/sdegenaar/zenify/tree/main/example/lib/demos/05_zen_query) — Query caching, invalidation, mutations, infinite & stream queries, batch cache operations (`ZenQueryFilter`)
- [06 Offline & Sync](https://github.com/sdegenaar/zenify/tree/main/example/lib/demos/06_offline_and_sync) — SharedPreferences ZenStorage, mutation queue & network simulator
- [07 Case Studies](https://github.com/sdegenaar/zenify/tree/main/example/lib/demos/07_case_studies) — Complete Todo and E-Commerce applications

---

## 🙏 Acknowledgements

- **[TanStack Query](https://tanstack.com/query)** by Tanner Linsley — For proving that async state deserves a first-class engine
- **[Riverpod](https://pub.dev/packages/riverpod)** by Remi Rousselet — For hierarchical scoping patterns in Flutter
- **[GetX](https://pub.dev/packages/get)** by Jonny Borges — For pioneering terse reactive syntax in Flutter

---

## 💬 Community & Support

- **Found a bug?** [Report it](https://github.com/sdegenaar/zenify/issues)
- **Have an idea?** [Discuss it](https://github.com/sdegenaar/zenify/discussions)
- **Need help?** Check our [documentation](https://github.com/sdegenaar/zenify/tree/main/doc)

---

## 🧠 AI Coding Assistant Setup

Using **Antigravity**, **Cursor**, **Claude Code**, or another AI coding assistant?

Zenify ships an official **AI Mastery Skill** that teaches your assistant the exact V3 API — `ZenRootScope`, `ZenContainer`, `ZenOverride`, `ZenContainerObserver`, `ZenListener`, `ZenSelector`, non-nullable `scope.find<T>()`, `ZenRoute(moduleBuilder:, page:)` params, `ZenService` auto-permanent semantics, and every anti-pattern to avoid.

**Add the skill to your project (one command):**

```bash
# From your Flutter app root
mkdir -p .agents/skills/zenify
curl -sSL https://raw.githubusercontent.com/sdegenaar/zenify/main/.agents/skills/zenify/SKILL.md \
  -o .agents/skills/zenify/SKILL.md
```

Or copy it manually from [`.agents/skills/zenify/SKILL.md`](https://github.com/sdegenaar/zenify/blob/main/.agents/skills/zenify/SKILL.md), or point any LLM/IDE directly at [`llms.txt`](https://raw.githubusercontent.com/sdegenaar/zenify/main/llms.txt).

Once added, any Antigravity/Cursor/Claude Code session in your project will automatically load Zenify mastery — producing idiomatic, correct V3 code from the first prompt.

---

## 📄 License

MIT License — see the [LICENSE](https://github.com/sdegenaar/zenify/blob/main/LICENSE) file.
