<div align="center">
  <h1>Zenify</h1>
  <p><em>GetX-level ergonomics. Riverpod-grade isolation. TanStack Query built in.</em></p>
  <p><b>Zero-Singleton Containers • Scoped DI & Auto-Disposal • Query Caching & Offline Sync • Zero Dependencies • No Codegen</b></p>
</div>

[![pub package](https://img.shields.io/pub/v/zenify.svg)](https://pub.dev/packages/zenify)
[![likes](https://img.shields.io/pub/likes/zenify?logo=dart)](https://pub.dev/packages/zenify/score)
[![pub points](https://img.shields.io/pub/points/zenify?logo=dart)](https://pub.dev/packages/zenify/score)
[![codecov](https://codecov.io/gh/sdegenaar/zenify/branch/main/graph/badge.svg)](https://codecov.io/gh/sdegenaar/zenify)
[![license: MIT](https://img.shields.io/badge/license-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

**Zenify `v3.0` is a complete, tree-scoped Flutter state management framework** uniting instantiable `ZenContainer` isolation (`ZenRootScope`), hierarchical DI with declarative `ZenOverride`s, structured `ZenContainerObserver` telemetry, fine-grained reactivity (`ZenObserver`, `ZenListener`, `ZenSelector`), and a native TanStack-style async & offline query engine — with **zero third-party dependencies**, **zero `material.dart` coupling**, **no code generation**, and **100% line coverage**.

```dart
// 1. Isolated root container — zero global singletons, auto-disposed on unmount
runApp(
  ZenRootScope(
    storage: myStorage,
    modules: [AppModule()],
    observers: [CrashlyticsObserver()],
    child: const MyApp(),
  ),
);

// 2. Parallel-safe widget tests — override root or deep route deps, zero Zen.reset()
await tester.pumpWidget(
  ZenRootScope(
    modules: [AppModule()],
    overrides: [ZenOverride.value<ApiClient>(FakeApiClient())],
    child: const MyApp(),
  ),
);

// 3. Fine-grained UI — auto-tracking, zero-rebuild side effects, leaf slice selection
ZenObserver(() => Text('${controller.count.value}'))
ZenListener<String?>(listen: ctrl.error, listener: (ctx, msg) => showToast(ctx, msg!), child: body)
ZenSelector<User, String>(rx: ctrl.user, selector: (u) => u.name, builder: (_, name) => Text(name))

// 4. Built-in server state — caching, SWR, pagination, offline queue & optimistic rollback
late final feedQuery = query<List<Post>>(queryKey: 'feed', fetcher: (_) => api.getPosts());
late final addPost   = listPutMutation<Post>(queryKey: 'feed', mutationFn: api.createPost);
```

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

## 🏛️ Built on Flutter's Foundations — Zero Hidden Global Magic

Every engineering constraint senior Flutter teams care about is built into the core:

- **Instantiable `ZenContainer` isolation:** Root scopes, child scope registries, `ZenQueryCache`, `ZenMutationQueue`, lifecycle observers, and active fetch/mutation counters all live on an instantiable `ZenContainer` bound via `ZenRootScope`. Mount side-by-side app trees or run parallel widget tests with **zero global singletons** and **zero `Zen.reset()`**. *(Existing `Zen.*` calls still work cleanly as a thin facade over `ZenContainer.global` for incremental migration.)*
- **Widget-tree DI & automatic disposal:** `ZenRoute` and `ZenProvider` resolve dependencies by walking Flutter's native `InheritedWidget` tree and dispose modules, controllers, workers, and scoped queries on `State.dispose()` — no mutable `currentScope` pointer and no `GetMaterialApp` lock-in.
- **Declarative overrides & observability:** Swap root or deep route dependencies in tests with `ZenOverride.value` / `.lazy` (without editing production modules), and forward every scope, query, stream, and mutation error to Crashlytics or Sentry from one `ZenContainerObserver`.
- **Native `ValueNotifier` reactivity:** `.obs()`, lazy glitch-free `RxComputed`, `Rx.batch()`, `ZenObserver`, `ZenListener`, and `ZenSelector` build directly on Flutter's `ValueNotifier` / `ValueListenable` — **zero third-party dependencies**, **zero `material.dart` imports**, and **100% line coverage** enforced in CI.
- **Self-diagnosing mistakes:** In debug mode, `ZenDependencyNotFoundException` automatically detects split-brain lookups between `ZenContainer.global` (`Zen.find` / `.to`) and active `ZenRootScope` containers and prints the exact container name and fix.

### How Zenify v3 Compares

Every major Flutter state solution makes deliberate trade-offs. Zenify is built for teams that want **Riverpod-grade isolation** and **TanStack Query caching** without **codegen or Bloc ceremony**:

| Capability | Zenify v3 | Riverpod | Bloc / Cubit | GetX |
|---|---|---|---|---|
| **Zero-singleton container isolation** | ✅ `ZenRootScope` / `ZenContainer` | ✅ `ProviderScope` / `ProviderContainer` | ✅ Widget-tree `BlocProvider` | ❌ Global singleton map |
| **Declarative test overrides (no `reset()`)** | ✅ `ZenOverride.value` / `.lazy` | ✅ `overrideWithValue` / `overrideWith` | ⚠️ Per-widget `BlocProvider.value` | ❌ Manual global swap + `Get.reset()` |
| **Structured error & lifecycle observers** | ✅ `ZenContainerObserver` | ✅ `ProviderObserver` | ✅ `BlocObserver` | ❌ Ad-hoc logging |
| **Zero-rebuild side effects & slice selectors** | ✅ `ZenListener`, `ZenSelector` | ✅ `ref.listen`, `.select()` | ✅ `BlocListener`, `BlocSelector` | ❌ Workers only |
| **Built-in query cache, SWR & offline queue** | ✅ `ZenQuery`, `ZenInfiniteQuery`, `ZenMutationQueue` | ⚠️ Manual / external packages | ❌ Manual / external packages | ❌ None |
| **No code generation (`build_runner`)** | ✅ Zero codegen | ⚠️ Optional (recommended in v2/v3) | ✅ Zero codegen | ✅ Zero codegen |
| **No router / `MaterialApp` lock-in** | ✅ Pure `widgets.dart`, any router | ✅ Pure `widgets.dart`, any router | ✅ Pure `widgets.dart`, any router | ❌ `GetMaterialApp` ecosystem |
| **Zero third-party runtime dependencies** | ✅ `flutter` SDK only | ❌ External deps | ❌ External deps | ✅ Minimal |

---

> **Upgrading from v2.x to v3.0.0?** `Zen.*` remains fully supported as a facade over `ZenContainer.global`; adopting `ZenRootScope` is incremental.
> [V3.0.0 Migration Guide →](https://github.com/sdegenaar/zenify/blob/main/doc/migration_v3_0_0.md)

> **Coming from GetX?** Keep the terse `.obs()` + controller ergonomics while upgrading to tree-scoped isolation, `ZenOverride`, and `ZenQuery`.
> [GetX Migration Guide →](https://github.com/sdegenaar/zenify/blob/main/doc/migration_guide.md)

> **Still on V1?** [V1 → V2 Migration Guide →](https://github.com/sdegenaar/zenify/blob/main/doc/migration_v2_0_0.md)

---


## 🏗️ Understanding Scopes (The Foundation)

Every Flutter developer has written this — the manual lifecycle tax:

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

## 🚀 Quick Start (30 seconds)

### 1. Install

```yaml
dependencies:
  zenify: ^3.0.0
```

### 2. Initialize

```dart
void main() {
  runApp(
    ZenRootScope(
      modules: [AppModule()],
      child: const MyApp(),
    ),
  );
}
```

> Prefer the classic imperative style? `Zen.init(); runApp(const MyApp());` continues to work identically via `ZenContainer.global`.

### 3. Create a Controller

```dart
class CounterController extends ZenController {
  final count = 0.obs();
  void increment() => count.value++;
}
```

### 4. Provide & Consume

```dart
// 1. Register — in your module, put the controller into its scope
class CartModule extends ZenModule {
  @override
  void register(ZenScope scope) {
    scope.put<CartController>(CartController());
  }
}

// In your router — ZenRoute creates the scope and runs the module:
ZenRoute(
  moduleBuilder: () => CartModule(),
  page: const CartPage(),
)

// 2. Consume — controller is injected directly into build(), zero lookup code
class CartPage extends ZenView<CartController> {
  const CartPage({super.key});

  @override
  Widget build(BuildContext context, CartController controller) {
    return Column(
      children: [
        // 3. React — auto-rebuilds when itemCount changes
        ZenObserver(() => Text('${controller.itemCount.value} items')),
        ElevatedButton(
          onPressed: controller.checkout,
          child: const Text('Checkout'),
        ),
      ],
    );
  }
}
```

**That's it.** The controller is scoped to the route, auto-disposed on pop, multi-instance safe.

[See complete example →](example/lib/demos/01_counter/counter_demo.dart)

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
- ✅ `Rx.batch()` + lazy, glitch-free `RxComputed` + `obsComputed()`
- ✅ `container.isFetching`, `container.isMutating` & `container.isMutatingKey(key)` hooks (plus global `Zen.*` facade)
- ✅ `ZenQueryFilter` — declarative batch ops (`setQueriesData`, `cancelQueries`, `resetQueries`, `removeQueries`, `invalidateQueries`, `refetchQueries`)

[See ZenQuery Guide →](https://github.com/sdegenaar/zenify/blob/main/doc/zen_query_guide.md)

### 3. Offline-First Resilience

Offline support isn't a plugin you add. It's how Zenify's query engine is architected. Queries return stale data from disk instantly while fetching fresh data in the background. Mutations that fail when offline are queued, persisted, and automatically replayed when the connection returns.

```dart
// Auto-persist data to disk — survives app restarts
final postsQuery = ZenQuery<List<Post>>(
  queryKey: 'posts',
  fetcher: (_) => api.getPosts(),
  config: ZenQueryConfig(
    persist: true,
    networkMode: NetworkMode.offlineFirst,
  ),
);

// Queue mutations when offline — auto-replay when back online
final createPost = ZenMutation<Post, Post>(
  mutationKey: 'create_post',
  mutationFn: (post) => api.createPost(post),
);
```

**Key capabilities:**
- **Storage agnostic** — Hive, SharedPreferences, SQLite, or any `ZenStorage` implementation
- **Mutation queue** — Actions queued and auto-replayed on reconnect
- **Optimistic updates** — Update UI immediately, sync later
- **Network modes** — Control how queries behave offline (`offlineFirst`, `online`, `always`)

[See Offline Guide →](https://github.com/sdegenaar/zenify/blob/main/doc/offline_guide.md)

### 4. ZenView — Pages, Screens & Widgets

By extending `ZenView<T>`, the controller is injected directly into `build()`. No `context.read<T>()`, no `BlocBuilder`, no `ref.watch()`. The controller arrives as a typed parameter — see the [Quick Start](#-quick-start-30-seconds) above for the full Register → Consume → React pattern.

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

// 2. ZenListener — one-off UI side effects with BuildContext, ZERO child rebuilds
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

### Global Services: `of(context)` (`ZenRootScope`) vs. `.to` (`Zen.init`)

> **Using `ZenRootScope` (recommended in v3.0)?** Services live in that tree's `ZenContainer`, **not** `ZenContainer.global` — prefer `static CartService of(BuildContext context) => context.findInScope<CartService>();` in widgets (and constructor injection or `container.find<CartService>()` in controllers). Keep `.to` only when using the classic global `Zen.init()` / `Zen.put()` facade.

```dart
class CartService extends ZenService {
  // Recommended for ZenRootScope (container-isolated & override-safe):
  static CartService of(BuildContext context) =>
      context.findInScope<CartService>();

  // Optional shortcut when using the global Zen.init() / Zen.put() facade:
  static CartService get to => Zen.find<CartService>();

  final items = <CartItem>[].obs();
  void addToCart(Product product) => items.add(CartItem.fromProduct(product));
}

// In a ZenRootScope app:
CartService.of(context).addToCart(product);

// Or in a classic Zen.init() app:
Zen.put<CartService>(CartService());
CartService.to.addToCart(product);
```

### App-Wide Reactive State (Theme, Auth, Settings)

For app-wide reactive state that belongs to no single page, register it in `ZenRootScope` (`isPermanent: true` for plain `ZenController`s; automatic for `ZenService`) and consume via `of(context)` + `ZenObserver`. **Do not use `ZenView` for this** — `ZenView` is intended for page-level controllers scoped to a route.

```dart
class ThemeController extends ZenController {
  static ThemeController of(BuildContext context) =>
      context.findInScope<ThemeController>();

  final isDark = false.obs();
  final accentColor = Colors.blue.obs();

  void toggleDark() => isDark.value = !isDark.value;
}

// Register once on your ZenRootScope container
runApp(
  ZenRootScope(
    onInit: (container) {
      container.put<ThemeController>(ThemeController(), isPermanent: true);
    },
    child: const MyApp(),
  ),
);

// React to it anywhere inside ZenRootScope
final theme = ThemeController.of(context);
ZenObserver(() => Icon(
  theme.isDark.value ? Icons.dark_mode : Icons.light_mode,
))

// Access imperatively in callbacks
ElevatedButton(
  onPressed: () => ThemeController.of(context).toggleDark(),
  child: const Text('Toggle Theme'),
)
```

> **Rule of thumb:** If a controller belongs to one route → `ZenProvider.create` / `ZenProvider.scoped` + `ZenView`.
> If a controller is app-wide → `ZenRootScope` + `of(context)` + `ZenObserver` (or `Zen.put` + `.to` when using the classic global facade).

### Infinite Scroll Pagination & Memory Limits

```dart
final postsQuery = ZenInfiniteQuery<PostPage>(
  queryKey: ['posts'],
  maxPages: 3, // 🚀 Memory bounds: Keep at most 3 pages in RAM, evicting oldest
  infiniteFetcher: (cursor, token) => api.getPosts(cursor: cursor),
  getNextPageParam: (lastPage, pages) => lastPage.nextCursor,
  getPreviousPageParam: (firstPage, pages) => firstPage.prevCursor,
);

// Auto-load next page when reaching end
final pages = postsQuery.data.value ?? const [];
if (index == pages.length - 1) postsQuery.fetchNextPage();
```

### App-Wide Query & Mutation Hooks (`isFetching`, `isMutating`)

Show app-wide loading bars, spinners, or save overlays effortlessly without prop drilling. In `ZenRootScope` apps, read from `context.zenContainerRequired` (using `Zen.isFetching` reads `ZenContainer.global` and stays `false` for queries owned by a `ZenRootScope`):

```dart
final container = context.zenContainerRequired; // or use Zen.* with Zen.init()

// Progress bar at the top of the app
ZenObserver(() {
  if (container.isFetching) {
    return const LinearProgressIndicator();
  }
  return const SizedBox.shrink();
})

// Save/busy indicator for in-flight mutations
ZenObserver(() {
  if (container.isMutating) {
    return const SavingBadge();
  }
  return const SizedBox.shrink();
})
```

### Optimistic Updates

```dart
// Inside a ZenController — container-bound, auto-tracked, automatic rollback
late final createPost = listPutMutation<Post>(
  queryKey: 'posts',
  mutationFn: (post) => api.createPost(post),
  onError: (err, post) => logger.error('Create failed', err),
);
// Also available: listSetMutation, listRemoveMutation, putMutation, setMutation, removeMutation
// (and static ZenMutation.listPut(..., container: container) outside controllers)

// Advanced — full control
late final updateUser = mutation<User, UpdateArgs>(
  mutationFn: (args) => api.updateUser(args),
  onMutate: (args) {
    final previous = userQuery.data.value;
    userQuery.setData(args.toUser());
    return previous;
  },
  onError: (err, args, old) {
    if (old is User) userQuery.setData(old);
  },
);
```

### Real-Time Streams

```dart
final chatQuery = ZenStreamQuery<List<Message>>(
  queryKey: 'chat',
  streamFn: () => chatService.messagesStream,
);
```

---

## 🛠️ Advanced Features

- **Container isolation & overrides** — `ZenRootScope` / `ZenRootScope.value` + `ZenOverride.value` / `.lazy` (with `container.unusedOverrides` auditing)
- **Structured observability** — `ZenContainerObserver` hooks (`onScopeCreated`, `onScopeDisposed`, `onDependencyRegistered`, `onDependencyDeleted`, `onQueryError`, `onStreamQueryError`, `onMutationError`) for Crashlytics, Sentry, and analytics
- **Container status hooks** — `container.isFetching` & `container.isMutating` (and global `Zen.isFetching` / `Zen.isMutating`) for loading indicators with zero prop-drilling
- **Memory-bounded pagination** — `ZenInfiniteQuery.maxPages` caps RAM usage during long scroll sessions
- **Filtered fetch status** — `container.queryCache.isFetching(tag: ...)` checks status for any subset of queries
- **Split-brain debug diagnostics** — `ZenDependencyNotFoundException` detects `ZenContainer.global` ↔ `ZenRootScope` lookup mismatches in debug mode with exact container names and fixes
- **Effects** — Automatic loading/error/success state management ([guide](https://github.com/sdegenaar/zenify/blob/main/doc/effects_usage_guide.md))
- **Workers** — `ever`, `debounce`, `throttle`, `interval`, `condition` reactive handlers
- **Computed values** — Auto-updating derived state
- **Performance control** — Fine-grained: `ZenObserver`, `ZenSelector`, `ZenListener`, or manual `ZenUpdater`
- **DevTools** — Multi-container scope/query/mutation inspector

---

## 📱 Widget Quick Reference

| Widget | Use When | Rebuilds On |
|--------|----------|-------------|
| **ZenRootScope** | Root container boundary for an app or widget test (`.value` for borrowed) | Container swap only |
| **ZenProvider** | Scoped module or single controller (`.create` / `.scoped`) | Scope swap only |
| **ZenRoute** | Need module/scope per route with optional loading/error UI | Route navigation |
| **ZenView** | Building pages with controllers | Controller injected into `build()` |
| **ZenObserver** | Fine-grained reactive updates | `.obs()` value changes |
| **ZenListener** | One-off UI side effects (toasts, dialogs, navigation) with `listenWhen` | **Never rebuilds `child`** |
| **ZenSelector** | Watching a derived slice of immutable state (optional custom `equals`) | Selected slice changes only |
| **ZenUpdater** | Manual control over rebuild timing | `controller.update()` call |
| **ZenConsumer** | Access a controller, no rebuild | Never (manual) |
| **ZenQueryConsumer** | Fetch data inline, no controller needed | Query state changes |
| **ZenQueryBuilder** | Shared query instance across widgets | Query state changes |
| **ZenStreamQueryBuilder** | Real-time data streams | Stream events |
| **ZenEffectBuilder** | Async operations with loading/error states | Effect state changes |

**90% of the time, you'll use:**
- `ZenView` for pages
- `ZenObserver` for reactive UI
- `ZenQueryConsumer` for simple API calls
- `ZenQueryBuilder` when the query is shared across widgets

---

## 🔧 Configuration

```dart
void main() {
  // Optional: configure logging & environment (strictly typed ZenEnvironment)
  ZenConfig.applyEnvironment(ZenEnvironment.development);

  runApp(
    ZenRootScope(
      onInit: (container) {
        // Optional: set query defaults via ZenQueryClient
        container.put(
          const ZenQueryClient(
            defaultOptions: ZenQueryClientOptions(
              queries: ZenQueryConfig(
                staleTime: Duration(minutes: 5),
                cacheTime: Duration(hours: 1),
              ),
            ),
          ),
        );
      },
      child: const MyApp(),
    ),
  );
}
```

> Using the classic global facade? Call `Zen.init(); Zen.put(const ZenQueryClient(...));` before `runApp(...)`.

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
  zenify_devtools_extension: ^2.0.0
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

**4-Tab Inspector:**
1. **Scopes** — Visualize your 3-tier DI hierarchy (`RootScope`, modules, pages)
2. **Query Cache** — Monitor, refetch, cancel, reset, and batch-invalidate queries
3. **Mutations** — Track active mutations and inspect/replay the offline mutation queue
4. **Metrics** — Live scope, controller, service, query, and mutation counters

[Learn more →](https://pub.dev/packages/zenify_devtools_extension)

---

## 🎓 Learning Path

**New to Zenify?** Start here:

1. **5 minutes**: [Counter Demo](example/lib/demos/01_counter) — Basic reactivity
2. **10 minutes**: [Todo Demo](example/lib/demos/07_case_studies/todo_app) — CRUD with effects
3. **15 minutes**: [ZenQuery Guide](https://github.com/sdegenaar/zenify/blob/main/doc/zen_query_guide.md) — Async state management
4. **20 minutes**: [E-commerce Case Study](example/lib/demos/07_case_studies/ecommerce_app) — Real-world patterns
5. **30 minutes**: [Offline Demo](example/lib/demos/06_offline_and_sync) — Full offline-first app

**Building something complex?**
- [Hierarchical Scopes Guide](https://github.com/sdegenaar/zenify/blob/main/doc/hierarchical_scopes_guide.md) — Advanced DI
- [State Management Patterns](https://github.com/sdegenaar/zenify/blob/main/doc/state_management_patterns.md) — Architecture
- [Testing Guide](https://github.com/sdegenaar/zenify/blob/main/doc/testing_guide.md) — Unit, widget, integration

---

## 📚 Complete Documentation

### Core Guides
- [Reactive Core Guide](https://github.com/sdegenaar/zenify/blob/main/doc/reactive_core_guide.md)
- [ZenQuery Guide](https://github.com/sdegenaar/zenify/blob/main/doc/zen_query_guide.md)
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
- [Interactive Showcase](example/lib/main.dart) — All features in a runnable gallery
- [01 Counter](example/lib/demos/01_counter) — Simple reactive 3-step pattern
- [02 Reactivity](example/lib/demos/02_reactivity) — Observable values, `ZenObserver`, `ZenListener`, `ZenSelector` (with live rebuild counters), and Workers
- [03 Effects](example/lib/demos/03_effects) — ZenEffects async lifecycle management
- [04 Scopes & DI](example/lib/demos/04_scopes_and_di) — Side-by-side `ZenRootScope` isolation (`ZenOverride.value`, `ZenRootScope.value`, live `ZenContainerObserver` feed), GoRouter `ShellRoute`, and Navigator DI
- [05 ZenQuery](example/lib/demos/05_zen_query) — Query caching, invalidation, mutations, infinite & stream queries, batch cache operations (`ZenQueryFilter`)
- [06 Offline & Sync](example/lib/demos/06_offline_and_sync) — SharedPreferences ZenStorage, mutation queue & network simulator
- [07 Case Studies](example/lib/demos/07_case_studies) — Complete Todo and E-Commerce applications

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

## 📄 License

MIT License — see [LICENSE](LICENSE) file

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

Or copy it manually from [`.agents/skills/zenify/SKILL.md`](.agents/skills/zenify/SKILL.md).

Once added, any Antigravity/Cursor/Claude Code session in your project will automatically load Zenify mastery — producing idiomatic, correct V3 code from the first prompt.

---

## 🚀 Ready to Get Started?

```bash
flutter pub add zenify
```

**Choose your path:**
- New to Zenify? → [5-minute Counter Tutorial](example/lib/demos/01_counter)
- Want async superpowers? → [ZenQuery Guide](https://github.com/sdegenaar/zenify/blob/main/doc/zen_query_guide.md)
- Need offline support? → [Offline Guide](https://github.com/sdegenaar/zenify/blob/main/doc/offline_guide.md)
- Using GoRouter? → [GoRouter Integration](https://github.com/sdegenaar/zenify/blob/main/doc/gorouter_guide.md)
- Coming from GetX? → [Migration Guide](https://github.com/sdegenaar/zenify/blob/main/doc/migration_guide.md)
- Upgrading from v2.x? → [V3.0.0 Migration Guide](https://github.com/sdegenaar/zenify/blob/main/doc/migration_v3_0_0.md)
- Building something complex? → [Hierarchical Scopes Guide](https://github.com/sdegenaar/zenify/blob/main/doc/hierarchical_scopes_guide.md)
- Setting up tests? → [Testing Guide](https://github.com/sdegenaar/zenify/blob/main/doc/testing_guide.md)

**Experience the zen of Flutter development.**
