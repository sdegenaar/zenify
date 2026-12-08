# GetX to Zenify Migration Guide

Zenify is intentionally familiar to GetX developers. The reactive system (`.obs()`, `Obx()`), controller lifecycle (`onInit`, `onClose`), and DI verbs (`put`, `find`, `delete`) are all close enough that most migration is mechanical.

This guide covers every major GetX concept and its Zenify equivalent.

> **Why migrate from GetX?** 
> GetX is an incredibly productive and beloved library. Zenify preserves the same highly-ergonomic syntax (`.obs`) that developers love, while introducing `BuildContext`-safe hierarchical scopes. This ensures your components integrate cleanly into Flutter's native `Element` lifecycle, enabling high testability (backed by **>95% line test coverage**) and rock-solid architecture for growing enterprise teams, all while feeling immediately familiar.

---

## Migration Script

A script handles the mechanical parts automatically:

```bash
# Preview changes (dry run — no files modified)
dart tool/migrate_from_getx.dart /path/to/your/project --dry-run

# Apply changes
dart tool/migrate_from_getx.dart /path/to/your/project
```

> **Before running:** commit or stash your current changes so you can easily review the diff or revert if needed.
>
> The script uses text replacement, not AST parsing. It handles the common patterns reliably but cannot account for every codebase. Always run with `--dry-run` first, review the output, and verify with `dart analyze` after applying. It is provided as a convenience with no guarantees.

**What it converts automatically:**
- Import statements
- `GetxController` / `GetxService` → `ZenController` / `ZenService`
- `.obs` → `.obs()` (adds parentheses throughout)
- `Get.put` / `Get.find` / `Get.delete` / `Get.lazyPut` → Zen equivalents
- `Get.isRegistered` → `Zen.exists`
- `GetBuilder` / `GetX<T>` → `ZenUpdater` (`ZenBuilder` is fully removed in V2)
- `GetView<T>` → `ZenView<T>`
- `permanent:` → `isPermanent:` (parameter rename)

**What it flags for manual review:**
- Navigation (`Get.to`, `Get.back`, `Get.off`, `Get.offAll`)
- `GetMaterialApp` → `MaterialApp`
- `Bindings` → `ZenModule`
- Worker functions (`ever(`, `once(`, `debounce(`, `interval(`) → `ZenWorkers.*`
- `Get.context` → pass `BuildContext` explicitly
- `GetStorage` → `ZenStorage`
- `Get.snackbar` / `Get.dialog` / `Get.bottomSheet`
- GetX i18n (`.tr`)
- **`extends ZenView` — V2 requires updating `build()` to `build(BuildContext context, T controller)`** (cannot be done automatically without AST parsing — `dart analyze` will surface every instance as `invalid_override`)

After running the script: `dart analyze` will surface any remaining issues.

---

## Concept Map

| GetX | Zenify | Notes |
|------|--------|-------|
| `GetxController` | `ZenController` | Same lifecycle hooks |
| `GetxService` | `ZenService` | Same, but scoped by default |
| `.obs` | `.obs()` | Add parentheses |
| `Obx()` | `ZenObserver()` (`Obx` **removed in V2**) | Required rename |
| `GetBuilder` | `ZenUpdater` | `ZenBuilder` fully removed — rename required |
| `GetView<T>` | `ZenView<T>` | Same pattern |
| `Get.put()` | `scope.put()` / `container.put()` (or `Zen.put()` global facade) | Container-isolated with `ZenRootScope` |
| `Get.find()` | `context.findInScope<T>()` / `scope.find<T>()` (or `Zen.find<T>()`) | Non-nullable, throws when missing — `findOrNull()` is nullable |
| `Get.delete()` | `scope.delete()` / `container.delete()` (or `Zen.delete()`) | Same |
| `Get.lazyPut()` | `scope.putLazy()` / `container.putLazy()` (or `Zen.putLazy()`) | Same concept |
| `Bindings` | `ZenModule` / `ZenProvider.scoped<T>` | Scoped, not global |
| `GetMaterialApp` | `ZenRootScope(child: MaterialApp(...))` | Isolated root container; standard `MaterialApp` |
| `Get.to()` / `Get.back()` | Flutter Navigator or GoRouter | No built-in navigation |
| `ever`, `once`, `debounce`, `interval` | Controller `ever` / `once` / `debounce` / `interval` (or `ZenWorkers.*`) | Auto-disposed on `ZenController.onClose()` |
| `Get.snackbar()` on state change | `ZenListener<T>` + `ScaffoldMessenger` | Real `BuildContext`, zero child rebuilds |
| `GetStorage` | `ZenStorage` / `InMemoryStorage` | Interface-based |
| `GetConnect` / Async state | `ZenQuery` / `ZenMutation` | Much more capable |

---

## Step-by-Step Migration

### 1. Update pubspec.yaml

```yaml
# Remove
dependencies:
  get: ^4.6.5

# Add
dependencies:
  zenify: ^3.0.0
```

### 2. Update imports

```dart
// Before
import 'package:get/get.dart';

// After
import 'package:zenify/zenify.dart';
```

### 3. Initialize

```dart
// Before
void main() {
  runApp(GetMaterialApp(home: HomePage()));
}

// After (v3.0 recommended — isolated container, zero global singletons)
void main() {
  runApp(
    ZenRootScope(
      modules: [AppModule()], // optional root services
      child: const MaterialApp(home: HomePage()),
    ),
  );
}
```

> **Migrating incrementally?** The classic global facade (`await Zen.init(); runApp(MaterialApp(...));` with `Zen.put`/`Zen.find`) continues to work identically over `ZenContainer.global`, so you can port from GetX on day 1 and switch to `ZenRootScope` when ready. (Do not mix them in the same lookup — if `Zen.find<T>()` misses in debug mode while a `ZenRootScope` holds `T`, Zenify prints the exact container name and fix.)

---

## Controllers

The lifecycle is identical. The only differences are the base class name and `.obs()` parentheses.

```dart
// Before
class CounterController extends GetxController {
  final count = 0.obs;           // no parentheses
  final name = ''.obs;
  final items = <String>[].obs;

  @override
  void onInit() {
    super.onInit();
    // setup
  }

  @override
  void onClose() {
    // cleanup
    super.onClose();
  }
}

// After
class CounterController extends ZenController {
  final count = 0.obs();         // parentheses required
  final name = ''.obs();
  final items = <String>[].obs();

  @override
  void onInit() {
    super.onInit();
    // setup — identical
  }

  @override
  void onClose() {
    // cleanup — identical
    super.onClose();
  }
}
```

---

## Dependency Injection

```dart
// Before
Get.put(MyController());
Get.put(MyService(), permanent: true);
Get.lazyPut(() => MyController());
Get.lazyPut(() => MyController(), fenix: true);  // recreate after delete

final ctrl = Get.find<MyController>();
Get.delete<MyController>();

// After
Zen.put(MyController());
Zen.put(MyService(), isPermanent: true);  // note: isPermanent
Zen.putLazy(() => MyController());
Zen.putLazy(() => MyController(), alwaysNew: true);  // equivalent to fenix

// Get.find<T>() throws when missing — Zen.find<T>() behaves identically.
// Use findOrNull<T>() when the dependency might not be registered:
final ctrl = Zen.find<MyController>();          // throws if missing (like Get.find)
final ctrlOrNull = Zen.findOrNull<MyController>(); // returns null if missing
Zen.delete<MyController>();
```

---

## Reactive Widgets

```dart
// Before — all of these
Obx(() => Text('${controller.count}'))

GetX<MyController>(
  builder: (controller) => Text('${controller.count}'),
)

GetBuilder<MyController>(
  builder: (controller) => Text('${controller.count}'),
)

// After
ZenObserver(() => Text('${controller.count.value}'))  // reactive

ZenUpdater<MyController>(
  builder: (context, controller) => Text('${controller.count.value}'),
)
// ZenUpdater rebuilds when controller.update() is called.
// Use ZenObserver for automatic reactive rebuilds on .obs() changes.
// Note: ZenBuilder is fully removed in V2 — rename to ZenUpdater required.
```

---

## Page Widgets

```dart
// Before
class ProfilePage extends GetView<ProfileController> {
  @override
  Widget build(BuildContext context) {
    return Text(controller.name.value);
  }
}

// After
class ProfilePage extends ZenView<ProfileController> {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context, ProfileController controller) {
    return Text(controller.name.value);
  }
}
```

For per-instance use cases (e.g., a widget that needs a controller with parameters from its own fields), provide the controller at the callsite via `ZenProvider.create`:

```dart
// V2 — provide the controller at the callsite
ZenProvider.create<ProfileController>(
  create: () => ProfileController(userId: userId),
  child: const ProfileCard(),
)

class ProfileCard extends ZenView<ProfileController> {
  const ProfileCard({super.key});

  @override
  Widget build(BuildContext context, ProfileController controller) {
    return Text(controller.name.value);  // controller scoped to this subtree
  }
}
```

> **Tip:** For regular pages, prefer `ZenRoute` + `ZenModule` over `ZenProvider.create`. Use `ZenProvider.create` when the route has a single controller with no dependencies or when you are prototyping.

---

## Services

```dart
// Before
class AuthService extends GetxService {
  static AuthService get to => Get.find();

  final isLoggedIn = false.obs;

  Future<AuthService> init() async {
    // setup
    return this;
  }
}

// Register
await Get.putAsync(() async {
  final service = AuthService();
  return await service.init();
});

// After (v3.0 recommended — container-isolated & override-safe)
class AuthService extends ZenService {
  static AuthService of(BuildContext context) =>
      context.findInScope<AuthService>();

  final isLoggedIn = false.obs();

  @override
  void onInit() {
    super.onInit();
    // setup — called automatically
  }
}

// Register in ZenRootScope (ZenService is automatically permanent)
runApp(
  ZenRootScope(
    onInit: (container) => container.put<AuthService>(AuthService()),
    child: const MyApp(),
  ),
);

// Or, with the classic global facade (Zen.init()):
// Zen.put<AuthService>(AuthService());
```

---

## Bindings → Modules

GetX Bindings are global. Zenify Modules are scoped — dependencies are automatically disposed when you leave the feature.

```dart
// Before
class HomeBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut(() => HomeController());
    Get.lazyPut(() => UserRepository());
  }
}

GetPage(name: '/home', page: () => HomePage(), binding: HomeBinding())

// After — ZenModule requires a name and a register() method
class HomeModule extends ZenModule {
  @override
  String get name => 'HomeModule';  // required — must be unique across your app

  @override
  void register(ZenScope scope) {
    scope.putLazy(() => HomeController());
    scope.putLazy(() => UserRepository());
  }

  // Optional: async setup after dependencies are registered
  @override
  Future<void> onInit(ZenScope scope) async {
    final repo = scope.require<UserRepository>(); // throws if not registered
    await repo.preload();
  }

  // Optional: cleanup when the module's scope disposes
  @override
  Future<void> onDispose(ZenScope scope) async {}
}
```

`ZenRoute` creates a scope, loads the module, and disposes both when the widget leaves the tree:

```dart
// Wrap your page with ZenRoute — works with any router (GoRouter, Navigator, etc.)
ZenRoute(
  moduleBuilder: () => HomeModule(),
  page: HomePage(),
  scopeName: 'HomeScope',  // optional, used for debugging
)

// GoRouter example
GoRoute(
  path: '/home',
  builder: (context, state) => ZenRoute(
    moduleBuilder: () => HomeModule(),
    page: HomePage(),
  ),
)
```

For app-wide services loaded at startup, pass root modules to `ZenRootScope`:

```dart
void main() {
  runApp(
    ZenRootScope(
      modules: [
        CoreModule(),
        AuthModule(),
      ],
      child: const MyApp(),
    ),
  );
}
```

For a single route controller that needs dependencies from an enclosing `ZenRoute` or `ZenRootScope`, use `ZenProvider.scoped<T>`:

```dart
ZenProvider.scoped<LoginController>(
  create: (scope) => LoginController(auth: scope.find<AuthService>()),
  child: const LoginPage(),
)
```

---

## Workers

Zenify has direct equivalents for all GetX workers. Inside a `ZenController`, call the controller's built-in methods so they cancel automatically in `onClose()`:

```dart
// Before
ever(controller.count, (value) => print('changed: $value'));
once(controller.count, (value) => print('first change: $value'));
debounce(controller.count, (value) => search(value), const Duration(milliseconds: 500));
interval(controller.count, (value) => sync(value), const Duration(seconds: 1));

// After (inside a ZenController — auto-disposed on close)
@override
void onInit() {
  super.onInit();
  ever(count, (value) => print('changed: $value'));
  once(count, (value) => print('first change: $value'));
  debounce(count, (value) => search(value), const Duration(milliseconds: 500));
  interval(count, (value) => sync(value), const Duration(seconds: 1));
}
```

---

## Navigation

Zenify does not provide navigation helpers. Use Flutter's built-in Navigator or a dedicated router.

```dart
// Before
Get.to(() => DetailPage());
Get.back();
Get.off(() => LoginPage());
Get.offAll(() => HomePage());
Get.toNamed('/detail');

// After — standard Flutter Navigator
Navigator.push(context, MaterialPageRoute(builder: (_) => DetailPage()));
Navigator.pop(context);
Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => LoginPage()));
Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => HomePage()), (_) => false);

// Or use GoRouter (recommended for larger apps)
context.go('/detail');
context.pop();
```

Zenify's `ZenRoute` integrates with any router to provide scoped dependency injection per route — it is not a navigation API.

---

## Snackbars & Dialogs

GetX provides `Get.snackbar()` and `Get.dialog()`. Zenify does not — use Flutter's built-in APIs instead.

```dart
// Before
Get.snackbar('Title', 'Message');
Get.dialog(AlertDialog(...));
Get.bottomSheet(Container(...));

// After
ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Message')));
showDialog(context: context, builder: (_) => AlertDialog(...));
showModalBottomSheet(context: context, builder: (_) => Container(...));
```

---

## Storage

```dart
// Before (GetStorage)
final box = GetStorage();
box.write('token', 'abc123');
final token = box.read('token');
box.remove('token');

// After — implement ZenStorage with your preferred backend
// SharedPreferences example (see example/lib/demos/06_offline_and_sync/storage.dart):
runApp(
  ZenRootScope(
    storage: SharedPreferencesStorage(),
    child: const MyApp(),
  ),
);

// For widget tests — built-in, isolated, zero Zen.reset()
await tester.pumpWidget(
  ZenRootScope(
    storage: InMemoryStorage(),
    child: const MyApp(),
  ),
);
```

The `ZenStorage` interface is simple to implement for any backend:

```dart
class MyStorage implements ZenStorage {
  @override
  Future<void> write(String key, Map<String, dynamic> json) async { ... }

  @override
  Future<Map<String, dynamic>?> read(String key) async { ... }

  @override
  Future<void> delete(String key) async { ... }
}
```

---

## Async State

If you're managing async data with `GetxController` + manual `isLoading`/`hasError` flags, `ZenQuery` replaces the whole pattern:

```dart
// Before — typical GetX async pattern
class UserController extends GetxController {
  final isLoading = false.obs;
  final hasError = false.obs;
  final user = Rxn<User>();

  @override
  void onInit() {
    super.onInit();
    fetchUser();
  }

  Future<void> fetchUser() async {
    isLoading.value = true;
    hasError.value = false;
    try {
      user.value = await api.getUser();
    } catch (e) {
      hasError.value = true;
    } finally {
      isLoading.value = false;
    }
  }
}

// After — ZenQuery handles all of this
class UserController extends ZenController {
  late final userQuery = ZenQuery<User>(
    queryKey: 'user',
    fetcher: (_) => api.getUser(),
  );
}

// In UI — concise form (recommended)
controller.userQuery.when(
  data: (user) => UserCard(user),
  loading: () => CircularProgressIndicator(),
  error: (err, retry) => ErrorView(err, onRetry: retry),
)

// Or the explicit widget form
ZenQueryBuilder<User>(
  query: controller.userQuery,
  builder: (context, user) => UserCard(user),
  loading: () => CircularProgressIndicator(),
  error: (err, retry) => ErrorView(err, onRetry: retry),
)
```

You get caching, deduplication, retries, and background refetch for free.

---

## Service Access: `of(context)` vs. `.to`

In `v3.0.0` `ZenRootScope` apps, services live in your tree's isolated `ZenContainer` — **not** `ZenContainer.global`. Replace GetX's `.to` with `of(BuildContext context)` in widgets (just like `Theme.of(context)`), and use constructor injection or `late final svc = container.find<Svc>()` in controllers:

```dart
class CartService extends ZenService {
  // Recommended for ZenRootScope (isolated, override-safe, parallel-test-safe)
  static CartService of(BuildContext context) =>
      context.findInScope<CartService>();

  // Optional shortcut only when using the classic global Zen.init() / Zen.put() facade
  static CartService get to => Zen.find<CartService>();

  final items = <CartItem>[].obs();
}

// Usage in ZenRootScope apps
CartService.of(context).items.add(item);

// Usage in classic Zen.init() apps (unchanged from GetX for day-1 migration)
CartService.to.items.add(item);
```

---

## What GetX Has That Zenify Doesn't

Be aware of these before migrating:

| GetX Feature | Zenify | Alternative |
|---|---|---|
| `Get.to()` / navigation | None | GoRouter, AutoRoute, Navigator |
| `Get.snackbar()` | None | `ScaffoldMessenger` |
| `Get.dialog()` | None | `showDialog()` |
| `GetMaterialApp` theme/locale | None | Standard `MaterialApp` |
| Internationalization (`.tr`) | None | `flutter_localizations` |
| `GetConnect` HTTP client | None | `http`, `dio` |

If your app relies heavily on GetX navigation or i18n, factor that into your migration timeline.

---

## Migration Checklist

- [ ] Replace `get:` with `zenify: ^3.0.0` in `pubspec.yaml`
- [ ] Replace `import 'package:get/get.dart'` with `import 'package:zenify/zenify.dart'`
- [ ] Replace `GetMaterialApp` with `ZenRootScope(modules: [...], child: MaterialApp(...))` (or `await Zen.init()` for incremental day-1 migration)
- [ ] Rename `GetxController` → `ZenController`, `GetxService` → `ZenService`
- [ ] Add parentheses: `.obs` → `.obs()`
- [ ] Rename `GetView` → `ZenView`
- [ ] **Add controller parameter to every `ZenView.build()` override:** `build(BuildContext context)` → `build(BuildContext context, T controller)`
- [ ] Rename `GetBuilder` → `ZenUpdater` (**required** — `ZenBuilder` fully removed, will not compile)
- [ ] Replace `Get.put/find/delete` with `scope.put/find` / `context.findInScope<T>()` / `ZenProvider.scoped<T>` (or `Zen.put/find/delete` on day 1)
- [ ] Replace `Service.to` with `Service.of(context)` once on `ZenRootScope`
- [ ] Convert `Bindings` → `ZenModule` with `ZenRoute`
- [ ] Migrate `Get.to/back/off` to Flutter Navigator or GoRouter
- [ ] Migrate `Get.snackbar/dialog` to `ZenListener<T>` + `ScaffoldMessenger`/`showDialog`
- [ ] Replace GetStorage with a `ZenStorage` implementation passed to `ZenRootScope(storage: ...)`
- [ ] Replace manual async state with `ZenQuery`/`ZenMutation` (via controller `query()` / `mutation()` / `listPutMutation()`)
- [ ] Keep workers on `ZenController` (`ever`, `once`, `debounce`, `interval`) so they auto-dispose on close
- [ ] **Remove any `ZenRouteObserver` usage** — it was removed in V2. Use `ZenRoute` instead; it handles controller lifecycle automatically when the widget leaves the tree.
- [ ] Run `dart analyze` — fix any `invalid_override` errors on `ZenView.build`
- [ ] Run `flutter test`

---

## Need Help?

- [Documentation](../README.md)
- [GitHub Issues](https://github.com/sdegenaar/zenify/issues)
- [GitHub Discussions](https://github.com/sdegenaar/zenify/discussions)
