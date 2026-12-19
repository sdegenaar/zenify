---
name: zenify-mastery
description: Comprehensive guide for Zenify state management framework (V3+). Trigger this when working on Flutter apps using Zenify for ZenRootScope/ZenContainer isolation, dependency injection, ZenOverride, ZenContainerObserver, reactive state (.obs, ZenObserver, ZenListener, ZenSelector), ZenQuery (caching/offline), controllers, or route-bound modules.
---

# Zenify (V3.0+) Mastery Skill

Zenify is a tree-scoped Flutter state management framework combining instantiable `ZenContainer` isolation (`ZenRootScope`), hierarchical DI, declarative overrides (`ZenOverride`), structured observability (`ZenContainerObserver`), fine-grained reactivity (`ZenObserver`, `ZenListener`, `ZenSelector`), and server-state management (`ZenQuery`). Zero third-party dependencies. Zero `material.dart` dependency (pure `widgets.dart`). Zero code generation. All lifecycle disposal is automatic.

> **100% line coverage · zero third-party deps · pure `widgets.dart` · zero-singleton `ZenContainer`** as of `v3.0.0`.
>
> For deep dives, see the **[Reference Docs](#deep-dive-references)** at the bottom.

---

## 1. Core Mental Model: `ZenContainer` + 3-Tier Hierarchical Scoping

Every piece of runtime state (root scope, query cache, mutation queue, lifecycle manager, active counters) lives on an instantiable `ZenContainer` bound into the tree via `ZenRootScope` (`Zen.*` is a thin static facade over `ZenContainer.global`). Every dependency is tree-bound via `BuildContext` — just like `Theme.of(context)`.

```
┌──────────────────────────────────────────────────────────────┐
│  ZenRootScope (owns or borrows a ZenContainer)               │
│  • RootScope (App Lifetime): AuthService, ApiService, etc.   │
│  • Declarative overrides: [ZenOverride.value<Api>(FakeApi())]│
│  • Structured observers:  [CrashlyticsObserver()]            │
│  • Access: context.zenScopeRequired.find<T>() / Zen.find<T>()│
└──────────────────────────┬───────────────────────────────────┘
                           │
┌──────────────────────────▼───────────────────────────────────┐
│  ModuleScope (Feature / Route Lifetime)                      │
│  • Shared controllers across a multi-page flow               │
│  • Register: ZenRoute(moduleBuilder: () => MyModule(), ...)  │
│  • Access:  ZenView<T>  /  ZenConsumer<T>                    │
└──────────────────────────┬───────────────────────────────────┘
                           │
┌──────────────────────────▼───────────────────────────────────┐
│  PageScope (Page / Local Lifetime)                           │
│  • Single-page UI controllers                                │
│  • Register: ZenProvider.create<T>(create: () => T(), ...)   │
│  • Access:  ZenView<T>  /  ZenConsumer<T>                    │
└──────────────────────────────────────────────────────────────┘
```

| Needed where?    | Use                                                   |
| :--------------- | :---------------------------------------------------- |
| App / test root  | `ZenRootScope(modules: [...], overrides: [...], observers: [...], child: ...)` |
| Entire app       | `ZenService` in root module (`scope.put(AuthService())`) or `Zen.put()` |
| Across a feature | `ZenModule` + `ZenRoute(moduleBuilder: ...)`          |
| One page only    | `ZenProvider.create<T>(create: () => T())` + `ZenView<T>` |

---

## 2. Registration, Overrides & Observers (V3 API — Exact Params)

```dart
// App Bootstrap — zero singletons, frame-1 render unless `loading:` is passed
void main() {
  runApp(
    ZenRootScope(
      storage: SharedPreferencesStorage(),
      modules: [AppModule()],
      observers: [CrashlyticsObserver()],
      child: const MyApp(),
    ),
  );
}

// Isolated Widget Test — override any root or nested route dependency, zero Zen.reset()
await tester.pumpWidget(
  ZenRootScope(
    modules: [AppModule()],
    overrides: [
      ZenOverride.value<ApiClient>(FakeApiClient()),
      ZenOverride.lazy<PaymentGateway>(() => FakePaymentGateway()),
      ZenOverride.scoped<AuthRepo>((s) => FakeAuthRepo(api: s.find<ApiClient>())),
    ],
    child: const MyApp(),
  ),
);

// Module — V3 API: scope.find<T>() is NON-NULLABLE (use scope.findOrNull<T>() if optional)
class CheckoutModule extends ZenModule {
  @override
  String get name => 'CheckoutModule';

  @override
  void register(ZenScope scope) {
    scope.put<CheckoutController>(
      CheckoutController(
        cart: scope.find<CartService>(),        // inherits from ZenRootScope / parent (non-nullable!)
        payment: scope.find<PaymentService>(),  // throws ZenDependencyNotFoundException if missing
      ),
    );
    scope.put<AddressController>(AddressController());
  }
}

// ZenRoute — V3 API: moduleBuilder: and page: (NOT module: or child:)
GoRoute(
  path: '/checkout',
  builder: (context, state) => ZenRoute(
    moduleBuilder: () => CheckoutModule(),
    page: const CheckoutPage(),
    scopeName: 'CheckoutScope', // optional — aids debug logs
  ),
);

// Single-controller shortcuts — skip create() if overridden in ZenContainer
ZenProvider.create<CounterController>(
  create: () => CounterController(),
  child: const CounterPage(),
)

// When the controller needs dependencies from enclosing ZenRoute / ZenRootScope:
ZenProvider.scoped<LoginController>(
  create: (scope) => LoginController(auth: scope.find<AuthService>()),
  child: const LoginPage(),
)
```

**Scope & container inheritance rules:**
- `ZenRootScope` provides **both** `ZenContainer` (`context.zenContainer` / `context.zenContainerRequired`) and `container.rootScope` (`context.zenScope`).
- `ZenRoute` connects to nearest ancestor scope → `ZenRootScope.maybeOf(context)?.rootScope` → `Zen.rootScope` fallback ✅
- `ZenProvider` (bare) inherits parent `ZenScope` from the widget tree when present (including `ZenRootScope`) and skips `create()` when overridden via `ZenOverride` ✅
- Both `ZenProvider` and `ZenRoute` resolve full transitive `module.dependencies` graphs in topological order and call `module.onDispose(scope)` on unmount ✅
- `ZenController.query()` / `infiniteQuery()` / `streamQuery()` / `mutation()` automatically bind to the controller's owning `ZenContainer` ✅

---

## 3. Consuming Controllers

```dart
// ZenView<T> — primary pattern; controller injected into build() — compiler-enforced
class CheckoutPage extends ZenView<CheckoutController> {
  const CheckoutPage({super.key});

  @override
  Widget build(BuildContext context, CheckoutController controller) {
    return Scaffold(
      body: ZenObserver(() => Text('\$${controller.total.value}')),
      floatingActionButton: FloatingActionButton(
        onPressed: controller.placeOrder,
        child: const Icon(Icons.check),
      ),
    );
  }
}

// ZenConsumer<T> — for sub-widgets that can't extend ZenView
ZenConsumer<CheckoutController>(
  builder: (context, controller) => Text('\$${controller.total.value}'),
);

// context.controller<T>() / controllerOrNull<T>() — imperative tree-bound lookup
// Pass listen: false inside callbacks (onPressed/onTap) or State.initState()!
final ctrl = context.controller<CheckoutController>();
final maybeCtrl = context.controllerOrNull<CheckoutController>(listen: false);

// Optional services/dependencies in widget tree — NEVER chain maybeOf(context)?.find<T>()
final analytics = context.findInScopeOrNull<AnalyticsService>(listen: false);
final auth = ZenProvider.findOrNull<AuthService>(context, listen: false);

// Non-listening container access inside callbacks / initState():
final container = ZenRootScope.of(context, listen: false);

// App-level services inside ZenRootScope — prefer of(context) over .to
// (.to calls Zen.find<T>() which reads ZenContainer.global, NOT ZenRootScope!)
ZenObserver(() => Text('${CartService.of(context).items.length} items'))
```

> ❌ **V1 pattern removed:** `Widget build(BuildContext context)` with a magic `controller` getter and `createController` override no longer exist.

---

## 4. Reactivity

```dart
// Declare
final count = 0.obs();                 // RxInt
final name = ''.obs();                 // Rx<String>
final isLoading = false.obs();         // RxBool — .toggle(), .isTrue, .isFalse
final user = Rx<User?>(null);          // Nullable
final items = <String>[].obs();        // RxList — mutating methods auto-notify
final map = <String, dynamic>{}.obs(); // RxMap
final tags = <String>{}.obs();         // RxSet

// Computed — lazy & glitch-free; use `obsComputed()` inside ZenController for auto-disposal
late final greeting = obsComputed(() => 'Hello, ${name.value}!');

// Atomic multi-Rx updates — coalesces into a single rebuild / computed evaluation
Rx.batch(() {
  firstName.value = 'Ada';
  lastName.value = 'Lovelace';
});

// Observe in UI — wrap MINIMAL subtree
ZenObserver(() => Text('Count: ${controller.count.value}'))

// One-off side effects (toasts, dialogs, navigation) — ZERO child rebuilds
ZenListener<String?>(
  listen: controller.errorMessage,
  listenWhen: (prev, curr) => curr != null && curr != prev,
  listener: (context, msg) => showToast(context, msg!),
  child: const CheckoutBody(),
)

// Multiple side effects without nesting — ZenMultiListener (child is optional on each ZenListener)
ZenMultiListener(
  listeners: [
    ZenListener<String?>(
      listen: controller.errorMessage,
      listenWhen: (_, msg) => msg != null,
      listener: (context, msg) => showToast(context, msg!),
    ),
    ZenListener<bool>(
      listen: controller.didSave,
      listenWhen: (_, saved) => saved,
      listener: (context, _) => Navigator.of(context).pop(),
    ),
  ],
  child: const CheckoutBody(),
)

// Leaf slice rebuilds from immutable state — rebuilds only when slice changes
ZenSelector<UserState, String>(
  rx: controller.user,
  selector: (u) => u.name,
  builder: (context, name) => Text(name),
)

// ZenUpdater<T> — for non-reactive state; rebuilds on controller.update()
ZenUpdater<ManualController>(
  id: 'counter',
  builder: (context, ctrl) => Text('${ctrl.count}'),
)
```

---

## 5. Controllers & Services

```dart
class ProfileController extends ZenController {
  final UserService _svc;
  ProfileController(this._svc);

  final name = ''.obs();

  @override
  void onInit() {
    super.onInit();
    _load();
  }

  Future<void> _load() async => name.value = (await _svc.getProfile()).name;

  // Lifecycle: onInit → onReady → onPause / onResume → onClose (NOT onDispose)
}

class AuthService extends ZenService {
  // ZenService extends ZenController — auto-permanent in both Zen.put() and scope.put()
  static AuthService of(BuildContext context) =>
      context.findInScope<AuthService>();
  // Classic global-facade shortcut (only when using Zen.init() / Zen.put()):
  static AuthService get to => Zen.find<AuthService>();
  final isAuthenticated = false.obs();
}

// main.dart (v3.0 recommended — isolated ZenRootScope)
void main() {
  runApp(
    ZenRootScope(
      onInit: (container) {
        container.put(AuthService());                // ZenService — auto-permanent ✅
        container.put<ThemeController>(              // plain ZenController — explicit flag ✅
          ThemeController(),
          isPermanent: true,
        );
      },
      child: const MyApp(),
    ),
  );
}
```

---

## 6. Workers

```dart
// Controller-managed workers (call inside onInit — auto-disposed with controller)
// Note: Duration is a POSITIONAL argument (no `time:` named parameter)
debounce(query, (val) => search(val), const Duration(milliseconds: 300));
ever(query, (val) => log(val));
once(query, (val) => analytics.track(val));
interval(query, (val) => suggest(val), const Duration(seconds: 1));
throttle(query, (val) => submit(val), const Duration(milliseconds: 500));
condition(query, (val) => val.length > 2, (val) => search(val));

// ZenWorkers.* static factories return a ZenWorker with .pause()/.resume()/.dispose()
```

---

## 7. ZenQuery, Mutations, Pagination & Streams

```dart
// Define — inside a controller using explicit auto-tracked factories
// (safe in `late final` fields — auto-disposes with controller even when first read in build())
late final userQuery = query<User>(
  queryKey: ['user', 'current'],
  fetcher: (token) async {
    final ct = CancelToken();          // e.g. Dio's CancelToken
    token.onCancel(() => ct.cancel()); // wire cancel token
    return api.fetchCurrentUser(cancelToken: ct);
  },
  config: const ZenQueryConfig(
    staleTime: Duration(minutes: 5),
    cacheTime: Duration(hours: 1),
    retryCount: 3,
    persist: true,                     // partial override preserves ZenQueryClient defaults!
    enableBackgroundRefetch: true,
  ),
  tags: ['user', 'profile'],
);

// Also available on ZenController: infiniteQuery(), streamQuery(), mutation(),
// listPutMutation(), listSetMutation(), listRemoveMutation(), putMutation(),
// setMutation(), removeMutation(), obsComputed()

// Consume — .when() shorthand (cleanest; supports keepPreviousData)
controller.userQuery.when(
  keepPreviousData: true,
  data: (user) => Text(user.name),
  loading: () => const ZenLoadingIndicator(),
  error: (e, retry) => ErrorView(e, onRetry: retry),
);

// Slice-select a query's data without extra rebuilds using ZenSelector or obsComputed:
ZenSelector<User?, String>(
  rx: controller.userQuery.data,
  selector: (u) => u?.name ?? '',
  builder: (_, name) => Text(name),
);

// Imperative cache-or-fetch (GoRouter redirects, deep links, module onInit):
final user = await container.ensureQueryData<User>(
  queryKey: ['user', 'current'],
  fetcher: () => api.fetchCurrentUser(),
  revalidateIfStale: true, // optional background SWR refresh
);
final fresh = await container.fetchQuery<User>(
  queryKey: ['user', 'current'],
  fetcher: () => api.fetchCurrentUser(),
  force: true, // rethrows on error (unlike prefetch)
);

// Or inline without a controller (supports tags & keepPreviousData)
ZenQueryConsumer<User>(
  queryKey: ['user', userId],
  tags: const ['user'],
  keepPreviousData: true,
  fetcher: (_) => api.fetchUser(userId),
  data: (user) => Text(user.name),
);

// Invalidate — pass the exact same key shape (or a ZenQueryFilter; also resubscribes ZenStreamQuery)
Zen.queryCache.invalidateQuery(['user', 'current']);
Zen.invalidateQueries(const ZenQueryFilter(tags: ['user']));

// Mutations — optimistic helpers with automatic rollback + offline queue support
final addPost = ZenMutation.listPut<Post>(
  queryKey: 'posts',
  mutationFn: (post) => api.createPost(post),
);

// Void mutations & offline queued state work cleanly with .when()
late final deletePost = mutation<void, String>(
  mutationKey: 'post:delete',
  mutationFn: (id) => api.deletePost(id),
);
deletePost.when(
  idle: () => const Text('Delete'),
  loading: () => const ZenLoadingIndicator(size: 18),
  queued: () => const Text('Queued offline'),
  success: (_) => const Text('Deleted'),
  error: (e) => Text('Retry: $e'),
);

// Offline dead-letter queue configuration (default maxRetries: 3)
ZenMutationQueue.instance.configure(
  maxRetries: 3,
  shouldRetry: (error) => error is! ValidationException,
  onDeadLetter: (job, error) => log('Dead-lettered ${job.mutationKey}: $error'),
);

// Global & per-key reactive status hooks
ZenObserver(() => Zen.isFetching ? const Text('Syncing...') : const SizedBox.shrink());
ZenObserver(() => Zen.isMutating ? const Text('Saving...') : const SizedBox.shrink());
ZenObserver(() => ZenMutation.isMutatingKey('post:delete') ? const Text('Deleting...') : const SizedBox.shrink());

// Global query defaults via ZenQueryClient (true partial-override merging)
Zen.put(
  const ZenQueryClient(
    defaultOptions: ZenQueryClientOptions(
      queries: ZenQueryConfig(staleTime: Duration(minutes: 5)),
    ),
  ),
);
```

> **ZenQuery vs ZenEffect:** Use `ZenQuery` / `ZenMutation` for server data that benefits from caching, retries, deduplication, or offline replay. Use `ZenEffect` for local one-shot async tasks (`effect.watch(controller, ...)` auto-disposes with `controller`).

### Offline Persistence (`ZenStorage` — Bring Your Own Backend)

Zenify ships zero third-party storage packages — implement the 3-method `ZenStorage` interface (`write`, `read`, `delete`) treating `Map<String, dynamic>` as **opaque JSON** (do **not** assume `json['data']`/`json['timestamp']` exist, because `ZenMutationQueue` also persists `{'queue': ..., 'deadLetter': ...}` through the same storage).

| Backend | Package | When to Use |
| :--- | :--- | :--- |
| `SharedPreferencesAsync` | `shared_preferences >=2.3` | Default simple cache (multi-isolate safe, no `getInstance()`) |
| `Hive CE` (`Box<String>`) | `hive_ce_flutter` | Fast large key-value caches (store `jsonEncode(json)` to avoid `Map<dynamic, dynamic>` cast bugs; supports `HiveAesCipher`) |
| `Drift` (SQLite) | `drift` | Apps already using Drift — single `(cacheKey, payload TEXT, updatedAt)` table storing `jsonEncode(json)` |
| `FlutterSecureStorage` | `flutter_secure_storage` | Auth tokens / PII — attach **per-query** via `ZenQueryConfig(storage: SecureZenStorage())`, not as the global cache |
| `InMemoryStorage` | Built-in (`zenify`) | Unit/widget tests and debug builds |

```dart
// Minimal SharedPreferencesAsync adapter (see doc/offline_guide.md for Drift, Hive CE & SecureStorage recipes)
class SharedPreferencesStorage implements ZenStorage {
  final String prefix;
  final SharedPreferencesAsync _prefs;
  SharedPreferencesStorage({this.prefix = 'zen_query_', SharedPreferencesAsync? prefs})
      : _prefs = prefs ?? SharedPreferencesAsync();

  @override
  Future<void> write(String key, Map<String, dynamic> json) =>
      _prefs.setString('$prefix$key', jsonEncode(json));

  @override
  Future<Map<String, dynamic>?> read(String key) async {
    final raw = await _prefs.getString('$prefix$key');
    if (raw == null) return null;
    final decoded = jsonDecode(raw);
    return decoded is Map<String, dynamic> ? decoded : null;
  }

  @override
  Future<void> delete(String key) => _prefs.remove('$prefix$key');
}
```

---

## 8. GoRouter — Key Patterns

```dart
// Basic: moduleBuilder + page params
GoRoute(
  path: '/profile/:id',
  builder: (context, state) => ZenRoute(
    moduleBuilder: () => ProfileModule(state.pathParameters['id']!),
    page: const ProfilePage(),
  ),
);

// ShellRoute — canonical V2 hierarchical DI (child scopes inherit automatically)
ShellRoute(
  builder: (context, state, child) => ZenRoute(
    moduleBuilder: () => AppShellModule(),
    page: AppShell(child: child),
  ),
  routes: [
    GoRoute(
      path: '/feed',
      builder: (context, state) => ZenRoute(   // inherits AppShell scope — zero config
        moduleBuilder: () => FeedModule(),
        page: const FeedPage(),
      ),
    ),
  ],
)
```

---

## 9. Widget Taxonomy

| Widget | Role | When to Use |
| :--- | :--- | :--- |
| `ZenRootScope` / `.value` | Root — owns or borrows `ZenContainer` + `rootScope` | App root, multi-root apps, isolated widget tests |
| `ZenProvider` | Provide — scope from a module | Multi-controller feature roots |
| `ZenProvider.create<T>` | Provide — single controller | Simple single-controller pages |
| `ZenRoute` | Provide — scope + route lifecycle | GoRouter / Navigator routes |
| `ZenView<T>` | Consume (extend) — page base class | Pages, screens |
| `ZenConsumer<T>` | Consume (compose) — inline builder | Sub-widgets |
| `ZenObserver` | React — rebuilds on `Rx<T>` changes | Reactive value display |
| `ZenListener<T>` / `ZenMultiListener` | React — single or flat multi-source side effects without rebuilding `child` | Toasts, dialogs, navigation |
| `ZenSelector<T, R>` | React — memoized slice rebuilds | Leaf widgets on immutable `Rx<State>` |
| `ZenUpdater<T>` | React — rebuilds on `update()` | Manual / batched rebuilds |
| `ZenQueryBuilder<T>` | Async — observes `ZenQuery` | Controller-owned queries |
| `ZenQueryConsumer<T>` | Async — self-contained query | Standalone queries |
| `ZenStreamQueryBuilder<T>` | Async — observes `ZenStreamQuery` | Real-time streams |
| `ZenEffectBuilder<T>` | Async — observes `ZenEffect` | One-shot async operations |
| `ZenLoadingIndicator` | UI — pure `widgets.dart` spinner | Material-free default loading indicator |

**Key principle:** DI access and reactivity are separate concerns — compose `ZenView` + `ZenObserver`/`ZenListener`/`ZenSelector`, never conflate them.

---

## 10. Critical Anti-Patterns

| ❌ ANTI-PATTERN | ✅ IDIOMATIC V3 |
| :--- | :--- |
| V1 `void dependencies() { register(() => ...) }` | `void register(ZenScope scope) { scope.put<T>(...) }` |
| `ZenRoute(module: M(), child: Page())` | `ZenRoute(moduleBuilder: () => M(), page: Page())` |
| `build(BuildContext context)` + magic `controller` getter | `build(BuildContext context, MyController controller)` |
| `void onDispose()` on `ZenController` | `void onClose()` on `ZenController` |
| `scope.find<T>()!` or `Zen.find<T>()!` | `scope.find<T>()` / `Zen.find<T>()` (both non-nullable; use `findOrNull<T>()` if optional) |
| `ZenProvider.maybeOf(context)?.find<T>()` / `context.zenScope?.find<T>()` | `context.findInScopeOrNull<T>()` or `ZenProvider.findOrNull<T>(context)` (`?.find<T>()` emits zero warnings and throws if `T` is absent!) |
| Calling `of(context)` / `findInScope` / `controller` in `initState()` or `onPressed` with `listen: true` | Pass `listen: false` (`context.findInScope<T>(listen: false)`, `context.controller<T>(listen: false)`, `ZenRootScope.of(context, listen: false)`) |
| `ZenConfig.applyEnvironment('prod')` | `ZenConfig.applyEnvironment(ZenEnvironment.production)` |
| `Zen.reset()` boilerplate in every widget test | `ZenRootScope(modules: [...], overrides: [ZenOverride.value<T>(fake)], child: ...)` |
| `tryAdd` / `RxResult` / `ZenSubscription` / `ZenConfig.strictMode` | Removed in `v3.0.0` — use direct methods with `try`/`catch` and `ZenWorker` |
| `debounce(rx, fn, time: Duration(...))` | `debounce(rx, fn, const Duration(...))` (positional) |
| `Zen.put(CartController())` for UI state | `ZenProvider.create` or `ZenRoute` + module |
| Reading `.value` outside `ZenObserver` | Wrap in `ZenObserver(() => ...)` |
| `FutureBuilder` for network data | `ZenQuery` + `.when()` |
| `isPermanent: true` on `Zen.put(MyService())` | Just `Zen.put(MyService())` — `ZenService` is auto-permanent |
| `ZenView<T>` to consume a `Zen.put<T>()` controller | `ZenObserver` + `.to` static getter (or put in `ZenRootScope`) |

---

## 11. Migration Cheat Sheet

| From GetX | From Riverpod / Bloc | Zenify V3 |
| :--- | :--- | :--- |
| Global `Get` | `ProviderScope` / `ProviderContainer` | `ZenRootScope` / `ZenContainer` |
| — | `overrides: [p.overrideWithValue(...)]` | `overrides: [ZenOverride.value<T>(...)]` |
| — | `ProviderObserver` / `BlocObserver` | `ZenContainerObserver` |
| `Get.put(Ctrl())` | `ChangeNotifierProvider` / `BlocProvider` | `ZenRoute(moduleBuilder:...)` / `ZenProvider.create` |
| `Get.find<Ctrl>()` | `Provider.of<T>(context)` / `ref.read` | `context.controller<T>()` / `scope.find<T>()` / `Zen.find<T>()` |
| `Obx(() => ...)` | `Consumer<T>` / `ref.watch` / `BlocBuilder` | `ZenObserver(() => ...)` |
| — | `BlocListener` / `ref.listen` | `ZenListener<T>(...)` |
| — | `BlocSelector` / `ref.watch(p.select(...))` | `ZenSelector<T, R>(...)` |
| `GetxController` | `Notifier` / `Cubit` / `Bloc` | `ZenController` |
| `GetxService` | Permanent Provider | `ZenService` (auto-permanent) |
| — | `FutureProvider` / `AsyncValue` | `ZenQuery<T>` + `.when()` |
| `ZenBuilder<T>` (V1) | — | `ZenUpdater<T>` (renamed) |
| `ZenControllerScope<T>` (V1) | — | `ZenProvider.create<T>` |

---

## 12. Key Verified V3.0 Behaviours

1. `scope.find<T>()` returns **non-nullable `T`** (throws `ZenDependencyNotFoundException` if missing) and walks the parent chain upward. Use `scope.findOrNull<T>()`, `context.findInScopeOrNull<T>()`, `ZenProvider.findOrNull<T>(context)`, or `context.controllerOrNull<T>()` for optional lookup — **never** chain `ZenProvider.maybeOf(context)?.find<T>()` (zero analyzer warnings, throws at runtime if `T` is absent). Pass `listen: false` in callbacks and `initState()` across `ZenProvider.of/maybeOf/findOrNull`, `context.findInScope/findInScopeOrNull`, `context.controller/controllerOrNull`, and `ZenRootScope.of/maybeOf`. `scope.require<T>()` aliases `scope.find<T>()`. `scope.exists<T>()` is side-effect-free and never instantiates lazy factories.
2. `ZenRootScope` owns (or `ZenRootScope.value(container: ...)` borrows) an isolated `ZenContainer` and exposes both `context.zenContainer` and `container.rootScope` (`context.zenScope`). `Zen.*` is a thin static facade over `ZenContainer.global`. Configuration params (`modules`, `overrides`, `observers`, `storage`) are read once on mount; pass `loading:` if frame-1 widgets depend on async `module.onInit()`.
3. `ZenRoute` connects to nearest ancestor scope → `ZenRootScope.maybeOf(context)?.rootScope` → `Zen.rootScope` fallback — root services are accessible via `scope.find<T>()` inside `register()`.
4. `ZenOverride.value<T>()` / `ZenOverride.lazy<T>()` intercept `put`/`putLazy` across root and nested scopes (including skipping `ZenProvider.create` factories) without disposing shared root overrides when child scopes pop. Check `container.unusedOverrides` in strict tests; debug mode warns if a concrete subtype is registered instead of an overridden supertype.
5. `ZenService` is **auto-permanent** in both `Zen.put()` and `scope.put()` — `isPermanent: true` is redundant.
6. `ZenController` is **not auto-permanent** — pass `isPermanent: true` explicitly for global registration. Controller `onInit()` exceptions safely restore `currentParentController`.
7. `ZenObserver`, `ZenListener<T>`, and `ZenSelector<T, R>` are **not scope-bound** — they work with any `Rx<T>` / `ValueListenable<T>`, with stack-based tracking for nested `RxComputed` / `ZenObserver` widgets.
8. `ZenView` is **strictly tree-bound** — works inside `ZenRootScope`, `ZenRoute`, and `ZenProvider`; a bare `Zen.put<T>()` outside any `ZenRootScope` + `ZenView<T>` throws `ZenControllerNotFoundException`.
9. **Zero `material.dart` dependency & multi-container DevTools** — Zenify's entire `lib/` surface uses `package:flutter/widgets.dart` / `foundation.dart` only, and all 17 `ext.zenify.*` endpoints (including `ext.zenify.getContainers`, `ext.zenify.getOverrides`, and optional `containerId` filtering) aggregate cleanly across `ZenContainer.activeContainers` while preserving 100% wire compatibility with `zenify_devtools_extension` `v2.0.0`.

---

## Deep-Dive References

These are the authoritative maintained docs — the agent should read them for detailed implementation guidance:

| Topic | File |
| :--- | :--- |
| Architecture & Design Decisions | [`doc/v2_architecture_design.md`](../../../doc/v2_architecture_design.md) |
| Reactive Core (all Rx types, computed, workers) | [`doc/reactive_core_guide.md`](../../../doc/reactive_core_guide.md) |
| ZenQuery (full config, pagination, streaming) | [`doc/zen_query_guide.md`](../../../doc/zen_query_guide.md) |
| Offline-First & ZenStorage | [`doc/offline_guide.md`](../../../doc/offline_guide.md) |
| Effects (`ZenEffect`, `createEffect`) | [`doc/effects_usage_guide.md`](../../../doc/effects_usage_guide.md) |
| GoRouter + ShellRoute | [`doc/gorouter_guide.md`](../../../doc/gorouter_guide.md) |
| Hierarchical Scopes (deep) | [`doc/hierarchical_scopes_guide.md`](../../../doc/hierarchical_scopes_guide.md) |
| State Management Patterns | [`doc/state_management_patterns.md`](../../../doc/state_management_patterns.md) |
| Testing (ZenContainer, ZenRootScope, ZenOverride, RxTester) | [`doc/testing_guide.md`](../../../doc/testing_guide.md) |
| Real-World Patterns (infinite scroll, mutations) | [`doc/real_world_patterns.md`](../../../doc/real_world_patterns.md) |
| Upgrading from V2 to V3.0.0 | [`doc/migration_v3_0_0.md`](../../../doc/migration_v3_0_0.md) |
| Migration from V1 / GetX / Riverpod | [`doc/migration_guide.md`](../../../doc/migration_guide.md) |
