# Migrating to Zenify v3.0.0

Zenify `v3.0.0` introduces **instantiable container isolation** (`ZenContainer` + `ZenRootScope`), **declarative overrides & observability** (`ZenOverride`, `ZenContainerObserver`), **side-effect & slice widgets** (`ZenListener`, `ZenSelector`), **unified non-nullable `ZenScope.find<T>()`**, and removes all APIs deprecated in `v2.6.0`.

> **Good news for existing apps:** `Zen.*` (`Zen.init()`, `Zen.put()`, `Zen.find()`, `Zen.queryCache`, etc.) continues to work identically as a thin static facade over `ZenContainer.global`. Adopting `ZenRootScope` and `ZenContainer` is **opt-in and incremental**.

---

## 1. Breaking Changes & Mechanical Upgrades

### 1.1 `ZenScope.find<T>()` is now non-nullable `T`

> **Watch out for silent runtime exceptions in apps that don't treat analyzer warnings as errors:** Code like `final x = scope.find<Opt>(); if (x != null)` or `scope.find<Opt>() ?? fallback` **still compiles** (Dart only emits `unnecessary_null_comparison` / `dead_null_aware_expression` *warnings*) and will throw `ZenDependencyNotFoundException` at runtime if `Opt` is missing.
>
> Scan your codebase in 2 seconds before upgrading:
> ```bash
> grep -rnE "\.find<[^>]+>\([^)]*\)\s*(\?\.|\?\?|==\s*null|!=\s*null)" lib/ test/
> ```

`scope.find<T>()` now matches `Zen.find<T>()`: it returns non-nullable `T` and throws `ZenDependencyNotFoundException` if missing. Use `scope.findOrNull<T>()` when a dependency is optional. (`scope.require<T>()` remains available as a non-deprecated alias.)

```dart
// Before (v2.x)
final api = scope.find<ApiClient>()!;
final optional = scope.find<AnalyticsService>();

// After (v3.0.0)
final api = scope.find<ApiClient>();
final optional = scope.findOrNull<AnalyticsService>();
```

`ZenTestContainer.find<T>()` likewise returns non-nullable `T` (paired with `findOrNull<T>()`).

---

### 1.2 `ZenConfig.applyEnvironment()` now requires `ZenEnvironment`

String arguments (`'dev'`, `'prod'`, `'test'`) are no longer accepted.

```dart
// Before (v2.x)
ZenConfig.applyEnvironment('production');

// After (v3.0.0)
ZenConfig.applyEnvironment(ZenEnvironment.production);
```

---

### 1.3 Removed `v2.6.0`-deprecated APIs

| Removed in `v3.0.0` | Replacement |
|---|---|
| `ZenConfig.strictMode` / `ZenConfig.configure(strict: ...)` | Remove (was a no-op setting) |
| `ZenSubscription` (`lib/di/zen_reactive.dart`) | `ZenWorker` or `controller.addDisposer()` |
| `RxResult`, `RxSuccess`, `RxFailure`, `RxErrorConfig`, `setRxErrorConfig`, `getRxErrorConfig`, `RxErrorHandling`, `RxAsyncErrorHandling`, `RxErrorUtils`, `RxCircuitBreaker` | Standard Dart `try` / `catch` (`RxException` remains exported) |
| `RxLogger` | `ZenLogger` |
| `try*` methods on `RxList`, `RxMap`, `RxSet`, `RxInt`, `RxDouble`, `RxBool`, `RxString`, `RxFuture`, `RxComputed` | Primary methods (`add`, `remove`, `updateKey`, `setData`, `refresh`, `increment`, etc.) with standard `try` / `catch` |
| `RxTesting.testErrorHandling` / `assertRxResult` / `withErrorConfig` | Standard `expect(() => ..., throwsA(...))` |

---

## 2. Adopting New `v3.0.0` Capabilities

### 2.1 Zero-Singleton Apps & Widget Tests with `ZenRootScope` + `ZenOverride`

Wrap your app (or widget test) in `ZenRootScope` to eliminate global singletons and `Zen.reset()` teardown:

```dart
// Production app
void main() {
  runApp(
    ZenRootScope(
      storage: myStorage,
      modules: [AppModule()],
      observers: [CrashlyticsObserver()],
      child: const MyApp(),
    ),
  );
}

// Isolated widget test — zero Zen.reset(), parallel-safe
testWidgets('renders mocked feed', (tester) async {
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
  expect(find.text('Mocked Post'), findsOneWidget);
});
```

- When `loading:` is omitted, `ZenRootScope` renders `child` immediately on **frame 1** (running `onInit` and module `register()` synchronously). Pass `loading:` (and optional `onError: (err, retry) => ...`) if frame-1 widgets depend on async `storage` hydration or `module.onInit()`.
- Configuration parameters (`modules`, `overrides`, `observers`, `storage`, `networkStream`, `onInit`) are read once when the owned container initializes; pass a new `Key` to recreate the container with different configuration.
- Use `ZenRootScope.value(container: myContainer, child: ...)` to bind an externally managed `ZenContainer` (borrowed containers are **not** disposed on unmount).

---

### 2.2 Pure-Dart Isolated Testing with `ZenContainer`

```dart
test('isolated unit test without Zen.reset()', () async {
  final container = ZenContainer(
    overrides: [ZenOverride.value<ApiClient>(FakeApiClient())],
  );
  addTearDown(container.dispose);

  final query = ZenQuery<User>(
    queryKey: 'user:1',
    container: container,
    fetcher: (_) => container.find<ApiClient>().getUser('1'),
  );
  expect((await query.fetch()).name, 'Ada');
});
```

---

### 2.3 Structured Observability with `ZenContainerObserver`

```dart
class CrashlyticsObserver extends ZenContainerObserver {
  @override
  void onQueryError(ZenQuery query, Object error, StackTrace stackTrace) {
    crashlytics.recordError(error, stackTrace, reason: 'Query ${query.queryKey}');
  }

  @override
  void onMutationError(
    ZenMutation mutation,
    Object error,
    StackTrace stackTrace,
  ) {
    crashlytics.recordError(error, stackTrace, reason: 'Mutation ${mutation.mutationKey}');
  }
}
```

---

### 2.4 Zero-Rebuild Side Effects (`ZenListener`) & Leaf Slice Rebuilds (`ZenSelector`)

```dart
// Run side effects (toasts, dialogs, navigation) without rebuilding child
ZenListener<String?>(
  listen: controller.errorMessage,
  listenWhen: (prev, curr) => curr != null && curr != prev,
  listener: (context, msg) => showToast(context, msg!),
  child: const CheckoutBody(),
)

// Rebuild only when a specific derived slice of immutable state changes
ZenSelector<UserState, String>(
  rx: controller.user,
  selector: (state) => state.displayName,
  builder: (context, name) => Text(name),
)
```
