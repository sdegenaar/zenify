## [3.1.0]

### Added
- **`fetchQuery<T>` & `ensureQueryData<T>` (`ZenQueryCache`, `ZenContainer`, `Zen`):** Imperative, deduplicated cache-or-fetch primitives for `GoRouter.redirect` guards, deep links, and `ZenModule.onInit` preloading. `fetchQuery<T>` returns cached data when fresh (or fetches with `force: true`), syncs active `ZenQuery<T>` instances, and rethrows errors; `ensureQueryData<T>` returns non-expired cached data immediately (with optional `revalidateIfStale: true` for background SWR refresh) or fetches on cache miss. `prefetch<T>` now shares the same cache-write & active-query sync path.
- **`ZenOverride.scoped<T>((scope) => ...)`:** Scope-aware declarative override mirroring `ZenProvider.scoped<T>`, allowing test fakes and feature flags to resolve sibling dependencies (`scope.find<T>()`) from either `rootScope` or the intercepted child `ZenRoute`/`ZenProvider` scope (with automatic child-scope disposal).
- **`ZenMultiListener` & Optional `ZenListener.child`:** Composes multiple heterogeneous `ZenListener<T>` widgets flatly without deep nesting or extra entry classes (`ZenMultiListener(listeners: [ZenListener<...>(...), ...], child: ...)`), with zero child rebuilds and a debug assertion preventing accidental inner-child loss. `ZenListener.child` is now optional (defaults to `SizedBox.shrink()` when used standalone).
- **`ZenQuery.when(keepPreviousData: ...)`:** Forwarded `keepPreviousData` on `ZenQueryWhenExtension.when(...)` for full parity with `ZenQueryBuilder` and `ZenQueryConsumer`.
- **DevTools v3 Additive Service Extensions & `ZenContainer.overrides`:** Added `ext.zenify.getContainers`, `ext.zenify.getOverrides` (consumed vs. unused overrides + kind), optional `containerId` filtering across read/action endpoints, additive `containerId`/`containerName` fields on scope/query/mutation-queue payloads (100% wire-compatible with `zenify_devtools_extension` `v2.0.0`), and a public `ZenContainer.overrides` getter.

### Fixed
- **`ZenQuery.setData` Error Recovery:** `setData` now clears `error.value` and transitions `ZenQueryStatus.error` → `ZenQueryStatus.success` so `fetchQuery`, `prefetch`, and manual `setData` cleanly recover an errored query.
- **`ZenOverride.lazy` Flag Validation:** Added eager `ArgumentError` validation when both `isPermanent: true` and `alwaysNew: true` are passed, matching `ZenOverride.scoped` and `ZenScope.putLazy`.

---

## [3.0.1]

### Added
- **`context.controller<T>({String? tag, bool listen = true})` & `context.controllerOrNull<T>({String? tag, bool listen = true})`:** Completes `{bool listen = true}` and nullable lookup parity across `ZenViewContextExtensions` so event callbacks (`onTap`, `onPressed`) and `State.initState()` can resolve controllers safely without subscribing to `InheritedWidget` updates.
- **Cross-platform `v2 → v3` Audit Mode (`--audit-v3`):** Added `dart tool/migrate_from_getx.dart <project_path> --audit-v3` to catch zero-warning `?.find<T>()` blind spots, non-global `.find<T>()` sites, and removed `v2.6.0`-deprecated APIs on macOS, Linux, and Windows.

### Changed
- **CI & Tooling Hardening:** Updated `.github/workflows/ci.yml` to analyze and format `tool/`, enforce zero `dart:io` (Web/WASM safety) and zero `package:flutter/material.dart` guardrails, run `dart pub publish --dry-run`, and analyze/test the `example/` app on every push and PR. Modernized `tool/migrate_from_getx.dart` guidance for `v3.x` (`ZenRootScope`, `ZenProvider.scoped`, `zenify: ^3.0.0`).

---

## [3.0.0]

### Highlights & Breaking Changes
> **Important `v2 → v3` upgrade note:** `ZenScope.find<T>()` now returns non-nullable `T` and throws `ZenDependencyNotFoundException` when missing.
> - **Zero-warning blind spot:** Null-aware receiver chains like `ZenProvider.maybeOf(context)?.find<T>()` or `context.zenScope?.find<T>()` produce **zero analyzer warnings** (even with warnings-as-errors) because `?.` keeps the expression type `T?`, yet throw at runtime whenever the scope exists without `T`.
> - Legacy null-checks like `final x = scope.find<T>(); if (x != null)` or `scope.find<T>() ?? fallback` also still compile (flagged only as analyzer *warnings*).
> - Audit all non-global `.find<` calls (`grep -rnE "\??\.find<" lib/ test/ | grep -vE "Zen\.find<"`) and switch optional lookups to `context.findInScopeOrNull<T>()` (pass `listen: false` in callbacks/`initState`), `ZenProvider.findOrNull<T>(context)`, or `scope.findOrNull<T>()` before shipping. See [`doc/migration_v3_0_0.md`](doc/migration_v3_0_0.md#11-zenscopefindt-is-now-non-nullable-t).

- **Instantiable `ZenContainer` & `ZenRootScope` Widget (Zero-Singleton Architecture):** All runtime state (root `ZenScope`, child scope registry, loaded modules, `ZenQueryCache`, `ZenMutationQueue`, `ZenLifecycleManager`, reactive fetch/mutation counters, and `ZenQueryConsumer` refcount tracking) now lives on an instantiable `ZenContainer`. Wrap your app or widget tests in `ZenRootScope` (owned, auto-disposed) or `ZenRootScope.value(container: ...)` (borrowed, compile-time safe) for complete state isolation, multi-root Flutter trees, and zero `Zen.reset()` teardown — while existing `Zen.*` static calls continue working seamlessly as a thin facade over `ZenContainer.global`.
- **Declarative `ZenOverride` & `ZenContainerObserver`:**
  - `ZenOverride.value<T>(fake)` and `ZenOverride.lazy<T>(() => fake)` override both root and nested route/module/provider dependencies cleanly in tests and feature flags without modifying production modules, with opt-in `container.unusedOverrides` inspection and debug warnings when a concrete subtype is registered instead of an overridden supertype.
  - `ZenContainerObserver` provides structured lifecycle & error hooks (`onScopeCreated`, `onScopeDisposed`, `onDependencyRegistered`, `onDependencyDeleted`, `onQueryError`, `onStreamQueryError`, `onMutationError`) for Crashlytics, Sentry, and analytics with built-in observer error isolation.
- **First-Class `ZenListener<T>` & `ZenSelector<T, R>` Widgets:**
  - `ZenListener<T>` triggers one-off UI side effects (toasts, dialogs, navigation) from any `ValueListenable` (`Rx<T>`, `RxComputed<T>`, `query.status`, `mutation.status`) with optional `listenWhen` and `fireImmediately` — with **zero child rebuilds**.
  - `ZenSelector<T, R>` memoizes a derived slice from any `ValueListenable` (with optional custom `equals`) so leaf widgets rebuild strictly when their slice changes.
- **Pit-of-Success API Unification (Breaking):**
  - `ZenScope.find<T>()` and `ZenTestContainer.find<T>()` now return non-nullable **`T`** and throw `ZenDependencyNotFoundException` when missing — matching `Zen.find<T>()` and eliminating the `scope.find<T>()!` footgun. Use `scope.findOrNull<T>()` (introduced in `v2.6.0`) for optional lookup. `scope.require<T>()` remains available as a non-deprecated alias.
  - `ZenConfig.applyEnvironment(ZenEnvironment environment)` is now strictly typed (removed untyped `dynamic` string input).
- **Clean Pruning of `v2.6.0`-Deprecated Internals (Breaking):**
  - Removed `ZenConfig.strictMode` and `ZenConfig.configure(strict: ...)`.
  - Removed `ZenSubscription` (`lib/di/zen_reactive.dart`).
  - Removed `RxResult`, `RxSuccess`, `RxFailure`, `RxErrorConfig`, `setRxErrorConfig`, `getRxErrorConfig`, `RxErrorHandling`, `RxAsyncErrorHandling`, `RxErrorUtils`, `RxCircuitBreaker`, `RxLogger`, deprecated `RxTesting` helpers, and all `try*` extension methods across `RxList`, `RxMap`, `RxSet`, `RxInt`, `RxDouble`, `RxBool`, `RxString`, `RxFuture`, and `RxComputed`. `RxException` remains exported from `lib/reactive/core/rx_exception.dart`.
- **Migration Guide:** See [`doc/migration_v3_0_0.md`](doc/migration_v3_0_0.md) for concise before/after upgrade recipes.

### Added
- **`ZenContainer`:** Instantiable isolation boundary owning `rootScope`, `queryCache`, `mutationQueue`, `lifecycleManager`, `activeFetches`, `activeMutations`, per-key mutation counters, overrides (`unusedOverrides`), observers, and a `WeakReference`-backed `activeContainers` registry for DevTools (the registry itself never retains containers; call `dispose()` — automatic with `ZenRootScope` — to release lifecycle observers). Exposes `Zen.container` for accessing `ZenContainer.global`.
- **`ZenRootScope` & `ZenRootScope.value` Widgets:** Binds an owned (`ZenRootScope(...)`) or borrowed (`ZenRootScope.value(container: ...)`) `ZenContainer` and its `rootScope` into the widget tree with optional `modules`, `overrides`, `observers`, `storage`, `mutationHandlers`, `networkStream`, synchronous `onInit`, optional `loading` / `onError` startup gates (instant frame-1 render when omitted), `ZenRootScope.of(context, listen: ...)` / `maybeOf(context, listen: ...)`, and `context.zenContainer` / `context.zenContainerRequired`.
- **`ZenOverride`:** `ZenOverride.value<T>(...)` and `ZenOverride.lazy<T>(..., alwaysNew: ...)` intercepting `put` / `putLazy` across root and nested scopes (including `ZenProvider.create` and `ZenProvider.scoped`).
- **`ZenProvider.scoped<T>`, `ZenProvider.findOrNull<T>` & `{bool listen = true}` Lookups:** Single-controller provider shortcut passing the newly created `ZenScope` into `create: (scope) => ...` so controllers cleanly inject parent `ZenRoute` / `ZenRootScope` dependencies without `Zen.find()` or an intermediate `Builder` (and still skips `create` when overridden via `ZenOverride`). Added static `ZenProvider.findOrNull<T>(context, {tag, listen})` and `{bool listen = true}` support on `ZenProvider.of`, `ZenProvider.maybeOf`, `context.findInScope`, `context.findInScopeOrNull`, `ZenRootScope.of`, and `ZenRootScope.maybeOf` so callbacks and `initState()` can look up scopes/containers safely without registering an `InheritedWidget` dependency.
- **Scope-Aware & Split-Brain Cross-Container Debug Diagnostics:** When `ZenScope.find<T>()` throws `ZenDependencyNotFoundException`, non-root widget-tree scopes now suggest registering in that scope/parent via `scope.put(...)` rather than `Zen.put(...)`, all standard suggestions include an explicit `findOrNull<T>()` / `context.findInScopeOrNull<T>()` hint for optional dependencies, and debug mode automatically detects split-brain registrations/overrides across `ZenContainer.global` ↔ active `ZenRootScope` containers in both directions (zero overhead on lookup hits, zero lazy-factory instantiation, and zero cross-tenant leakage between sibling custom containers).
- **`ZenContainerObserver`:** Abstract observer base class with `addObserver` / `removeObserver` / `observers` on `ZenContainer`.
- **`ZenListener<T>` & `ZenSelector<T, R>`:** Zero-rebuild side-effect listener and slice-selecting widgets.
- **Container-Scoped Query, Mutation & Debug APIs:** Optional `container:` parameter on `ZenQuery`, `ZenInfiniteQuery`, `ZenStreamQuery`, `ZenMutation` (including all 6 optimistic helpers `put`, `set`, `remove`, `listPut`, `listSet`, `listRemove`), `ZenQueryConsumer`, `ZenTestMode.forContainer()`, `ZenDebug.*`, `ZenHierarchyDebug.*`, and `ZenSystemStats.getStatsForContainers()`, plus auto-tracked, container-bound controller optimistic factories (`listPutMutation`, `listSetMutation`, `listRemoveMutation`, `putMutation`, `setMutation`, `removeMutation`) on `ZenControllerQueryExtension`.

### Fixed
- **Typed `ZenQueryConfig<T>(toJson: ...)` Merge Safety:** Fixed contravariant `toJson` type cast error when merging a typed `ZenQueryConfig<T>` against `ZenQueryConfig.defaults` or `ZenQueryClient` defaults.
- **Controller `onInit()` Exception Safety:** Hardened `ZenScope._initializeController` and `ZenLifecycleManager.initializeController` with `restoreParentOnInitError()` so an exception thrown during `onInit()` never leaves `ZenController.currentParentController` corrupted.
- **Multi-Container DevTools Compatibility:** Upgraded all 15 `ext.zenify.*` service extensions to aggregate across `ZenContainer.activeContainers` (skipping untouched `ZenContainer.global` when custom containers exist) while maintaining 100% wire compatibility with `zenify_devtools_extension` `v2.0.0`.

---

## [2.6.0]

### Highlights & Upgrade Notes
- **Production `ZenStorage` Recipes (Zero-Dependency Persistence):** Documented hardened, copy-paste `ZenStorage` adapters for `SharedPreferencesAsync`, `Drift`, `Hive CE` (`hive_ce_flutter`), and `FlutterSecureStorage` in `doc/offline_guide.md` and `.agents/skills/zenify/SKILL.md`, enforcing the opaque-JSON contract so both `ZenQueryCache` and `ZenMutationQueue` persist cleanly without schema or nested-map cast errors.
- **Hot-Path `Rx` De-Wrapping (Performance):** Primary `RxList`, `RxMap`, `RxSet`, `RxInt`, `RxDouble`, `RxBool`, `RxString`, and `RxFuture` mutations now execute directly without allocating `RxResult.tryExecute` closures or `RxSuccess` wrappers on every call.
- **Internal Lean-Out:** Deleted the unexported, unused `ZenReactiveSystem` dead subsystem (~300 lines removed from `lib/di/zen_reactive.dart`).
- **`v3.0.0` Deprecation Bridge:** Added `ZenScope.findOrNull<T>()` (symmetric with `Zen.findOrNull<T>()`) and `@Deprecated` annotations with migration hints on `ZenConfig.strictMode`, `ZenSubscription`, and legacy `try*` / `RxResult` / `RxLogger` APIs so teams can migrate incrementally ahead of `v3.0.0`.

### Added
- **`ZenScope.findOrNull<T>({String? tag})`:** Explicit nullable hierarchical dependency lookup on scopes, matching `Zen.findOrNull<T>()` in preparation for `v3.0.0` unifying `scope.find<T>()` to non-nullable `T`.
- **`RxMapExtensions.updateKey(key, updater, {ifAbsent})`:** Direct non-wrapped replacement for the deprecated `tryUpdate(...)` (named `updateKey` so it does not shadow `Rx.update`).
- **`RxFuture.setData(T data)`:** Direct non-wrapped replacement for the deprecated `trySetData(data)`.

### Changed
- **Direct `Rx` Mutation Hot Paths:** De-wrapped `add`, `remove`, `insert`, `insertAll`, `removeAt`, `clear`, `addAll`, `assignAll`, `removeWhere`, `retainWhere`, `sort`, `shuffle`, `replaceRange`, `bulkUpdate`, `increment`, `decrement`, `multiply`, `divide`, `modulo`, `power`, `toggle`, `setTrue`, `setFalse`, `append`, `prepend`, `toUpperCase`, `toLowerCase`, `trim`, `replace`, and `RxFuture.refresh()` from `RxResult` allocations while keeping existing bounds/zero-check error-logging behavior intact.
- **Actionable `ZenObserver` Warning:** Improved the empty-tracking warning message with a direct fix hint (read `.value` inside the builder or pass `suppressEmptyWarning: true`).
- **Offline Demo & Dartdocs:** Upgraded `example/lib/demos/06_offline_and_sync/storage.dart` to `SharedPreferencesAsync`, and fixed the `DriftStorage` dartdoc snippets in `lib/query/core/zen_storage.dart` and `lib/storage/storage.dart` (which previously assumed `json['data']`/`json['timestamp']` and crashed `ZenMutationQueue` persistence).

### Deprecated (Scheduled for removal in `v3.0.0`)
- `ZenConfig.strictMode` and `ZenConfig.configure(strict: ...)` (no-op setting with zero runtime readers).
- Passing `String` values to `ZenConfig.applyEnvironment()` (use `ZenEnvironment` enum values; logs a deprecation warning).
- `ZenSubscription` (unused wrapper from the removed internal `ZenReactiveSystem`; use `ZenWorker` or `controller.addDisposer()`).
- `RxResult`, `RxSuccess`, `RxFailure`, `RxErrorConfig`, `setRxErrorConfig`, `getRxErrorConfig`, `RxErrorHandling`, `RxAsyncErrorHandling`, `RxErrorUtils`, `RxCircuitBreaker`, `RxLogger`, `RxTesting` `RxResult`/`RxErrorConfig` helpers, and all `try*` extension methods across `RxList`, `RxMap`, `RxSet`, `RxInt`, `RxDouble`, `RxBool`, `RxString`, `RxFuture`, and `RxComputed` (use primary methods with standard Dart `try`/`catch`).

---

## [2.5.0]

### Highlights & Upgrade Notes
- **Explicit Auto-Tracked Controller Factories:** `ZenController` now provides `obsComputed()`, `query()`, `infiniteQuery()`, `streamQuery()`, and `mutation()` — guaranteeing automatic disposal even for `late final` fields first accessed during `build()`.
- **`Rx.batch()` & Lazy Glitch-Free `RxComputed`:** Multi-observable writes inside `Rx.batch(() { ... })` coalesce into a single notification/rebuild flush; unread `RxComputed` values skip recomputation until accessed, and diamond dependency graphs evaluate glitch-free once.
- **True Partial-Override `ZenQueryClient` Config:** `ZenQueryConfig` now tracks explicitly set fields internally while keeping all public getters non-nullable, so passing `const ZenQueryConfig(persist: true)` on a query preserves `ZenQueryClient` defaults (`staleTime`, `retryCount`, `networkMode`, etc.) instead of overwriting them.
- **`ZenMutationStatus.queued`:** Offline-queued mutations now transition to `ZenMutationStatus.queued` (`mutation.isQueued == true`) instead of `idle`. *Upgrade note:* exhaustive `switch (mutation.status.value)` statements should add a `ZenMutationStatus.queued` branch (`mutation.when()` stays backwards-compatible with an optional `queued:` callback defaulting to `idle()`).

### Added
- **Controller Factories:** `ZenController.obsComputed()` + `trackComputed()` and `ZenControllerQueryExtension` (`query`, `infiniteQuery`, `streamQuery`, `mutation`).
- **Reactive Batching:** `Rx.batch<T>()` and `Rx.isBatching` with nested batch support and round-trip no-op suppression.
- **Offline Dead-Letter Queue:** `ZenMutationQueue.configure(maxRetries: 3, shouldRetry:, onDeadLetter:)` with persisted `deadLetterJobs`, `deadLetterCount`, `retryDeadLetter(id)`, and `clearDeadLetters()`, plus `ZenMutationJob.copyWith()`.
- **Reactive Per-Key Mutation Status:** `ZenMutation.isMutatingKey(key)` and `ZenMutation.activeMutationsForKey(key)` are now fine-grained reactive inside `ZenObserver` and `computed()`.
- **Stream & Infinite Query Parity:**
  - `ZenStreamQuery` now accepts `Object queryKey` (e.g. `['chat', roomId]`) + `tags`, mirrors live events into `ZenQueryCache`, resubscribes on invalidation, cleans up on `clearScope()`, and appears in DevTools `ext.zenify.getQueries`.
  - `ZenInfiniteQuery` now forwards `tags` and `enabled`, honors `networkMode`, `retryCount`, backoff delays, and `fetchStatus` on `fetchNextPage()` / `fetchPreviousPage()`, and preserves existing pages & cursors when `fetch(force: true)` fails.
- **Doc-Snippet Compile Guard:** Added `test/docs/doc_snippets_compile_test.dart` so canonical README/SKILL snippets are verified by CI.

---

## [2.4.0]

### Highlights & Breaking-Adjacent Changes
- **Zero `material.dart` Dependency (Flutter 3.50+ Ready):** Removed all `package:flutter/material.dart` imports from `lib/` and `test/`. Default loading/error fallbacks in `ZenRoute`, `ZenQueryBuilder`, and `ZenStreamQueryBuilder` now use pure `widgets.dart` (`ZenLoadingIndicator` with a brightness-adaptive route surface). *Upgrade note:* widget tests asserting `find.byType(CircularProgressIndicator)` on default fallbacks should switch to `find.byType(ZenLoadingIndicator)`.
- **Consistent `ZenService` Permanence:** `scope.put(service)` now defaults `isPermanent = true` for `ZenService` instances (matching `Zen.put()`).
- **Typed Circular Module Exceptions:** Circular `ZenModule.dependencies` now throw `ZenCircularDependencyException` (with the full cycle chain) instead of `StateError`.

### Added
- **`ZenLoadingIndicator`:** Material-free, `RepaintBoundary`-isolated loading spinner exported from `zenify.dart`.
- **DevTools & Query Metadata:** Exposed `ZenQuery.lastFetchTime`, `fetchCount`, and `cacheKey`, plus optional `tag`/`tags` on `ZenScope.putQuery()` / `putCachedQuery()` and `ZenQueryConsumer`.
- **Transitive Module Resolution:** `ZenProvider` and `ZenRoute` now both resolve multi-level `module.dependencies` in topological order and run `onDispose` in reverse order.
- **Reactivity & Reset Helpers:** Added `RxBool.isTrue` / `isFalse`, `ZenQueryCache.reset()` / `hasCachedData()` / `clearCacheEntry()`, and `ZenMutationQueue.reset()` (all wired into `Zen.reset()`).

### Fixed
- **DevTools Service Extensions (`ext.zenify.*`):** Fixed `NoSuchMethodError` in `ext.zenify.getQueries` (which caused `zenify_devtools_extension` to fall back to mock data), aligned all 15 endpoints with `zenify_devtools_extension` `v2.0.0`, added error-safe JSON responses, and enabled DevTools actions on scoped queries.
- **DI, Scopes & Lifecycle:** Prevented scope ID collisions, eliminated duplicate `onPause`/`onResume` callbacks on nested controllers, made `ZenScope.exists<T>()` side-effect-free, fixed cross-type tag collisions and permanent-factory cleanup, and tracked standalone `ZenProvider` scopes in lifecycle & DevTools.
- **Reactive Core & Effects:** Upgraded `RxTracking` to a nested tracking stack, prevented `toString()` from registering spurious dependencies, auto-cleaned `RxTimingUtils` timers and `ZenEffectWatch` watchers on disposal, and hardened `RxFuture` / `switchMap` / `whereNotNull` / `tryRemoveKey`.
- **`ZenQuery`, `ZenMutation` & Offline Queue:** Replaced retry delays with real cancellable timers (`cancel`/`reset`/`dispose` abort backoff immediately), fixed stale-while-revalidate on remount, scoped `cacheKey` consistency, cache hydration timestamps, `clearScope()` eviction, optimistic rollback when cache was previously empty, `ZenMutation<void, T>.when()`, and startup offline queue replay.
- **Widgets:** Hardened `ZenObserver`, `ZenRoute`, `ZenProvider`, `ZenUpdater`, `ZenQueryConsumer` (`keepPreviousData`), and `ZenStreamQueryBuilder` against disposal races and stale listener leaks.

### Documentation
- Synced `README.md`, `SKILL.md`, and `doc/*.md` with `v2.4.0` APIs and fixed all broken doc links.

---

## [2.3.1]

### Added
- **Official AI Agent Skill (`zenify-mastery`):** Integrated `.agents/skills/zenify/SKILL.md` to train Antigravity, Cursor, and Claude Code assistants on accurate, idiomatic Zenify V2 syntax, scope lifecycles, and anti-pattern prevention. Includes a one-command skill installer in `README.md` for easy adoption in any Zenify project.
- **100% Test Coverage Suite:** Added edge-case test suites across controller lifecycle disposal, core debug statistics, query sharing, and reactive type extensions.
- **Coverage & Hook Verification Tooling:** Added `tool/check_coverage.dart` and `tool/install_hooks.dart` for local and CI automated 100% coverage gating.

### Changed
- Refactored coverage ignore pragmas across `lib/` from per-line (`// coverage:ignore-line`) to block-level (`// coverage:ignore-start/end`) for cleaner readability. No behavioral changes.

---

## [2.3.0]

### Added
- **`ZenQueryFilter` — Declarative Multi-Query Filtering:** A new `ZenQueryFilter` class and `QueryTypeFilter` enum provide a unified, composable filter for targeting multiple queries in batch operations. Supports:
  - **Key matching**: Exact match (`exact: true`), hierarchical prefix (`:`, `/`, `.` delimiters), and glob wildcards (`user:*`, `*:comments`, `*feed*`).
  - **Tag matching**: `tags: ['feed']` with `matchAllTags` toggle for any-tag vs all-tags semantics.
  - **Type filtering**: `QueryTypeFilter.active`, `.inactive`, `.stale`, `.fetching`.
  - **Explicit state flags**: `isFetching: true/false`, `isStale: true/false`.
  - **Custom predicates**: `predicate: (query) => ...` for arbitrary logic.
- **Batch Query Cache Operations on `ZenQueryCache` and `Zen`:**
  - `setQueriesData<T>(filter, updater)` — Functionally update cached data across all matching queries and immediately notify reactive UI listeners.
  - `cancelQueries(filter)` — Programmatically cancel in-flight network requests for all matching queries.
  - `resetQueries(filter)` — Reset all matching queries to their initial/idle state.
  - `removeQueries(filter)` — Purge all matching queries and cached entries from memory.
  - `invalidateQueries(filterOrPredicate)` — Enhanced to accept `ZenQueryFilter`, key predicate `bool Function(String)`, query predicate `bool Function(ZenQuery)`, or `null` (all queries).
  - `refetchQueries(filterOrPredicate)` — Enhanced with the same overloaded signature as `invalidateQueries`, executing all refetches concurrently via `Future.wait`.
  - `getQueries([ZenQueryFilter?])` — Returns all active non-disposed queries matching an optional filter.
  - `getMatchingKeys(ZenQueryFilter)` — Returns keys across **both** mounted queries and unmounted cache-only entries (e.g. from prefetch).
- **`ZenQuery.cancel([String reason])` — Public Programmatic Cancellation:** Cancel an in-flight query request directly, aborting the active network token, cancelling any retry backoff timer, and resetting `fetchStatus` to `idle`.

### Fixed
- **`removeQuery` Tag Index Leak:** `removeQuery` now correctly calls `_unindexTags` and cleans up `_scopeQueries` on removal. Previously, removing a query from the cache left dangling key references in `_tagIndex`, causing `getKeysByTag`, `invalidateQueriesByTag`, and `refetchQueriesByTag` to return or attempt to operate on entries that no longer exist.

### Example App
- **Batch Cache Operations Demo** (`example/lib/demos/05_zen_query`, Advanced Features tab): Interactive showcase of all six `ZenQueryFilter` batch operations with live reactive query state cards, a timestamp activity log, and dark/light-mode-adaptive styling. Demonstrates `setQueriesData`, `cancelQueries`, `resetQueries`, `removeQueries`, `invalidateQueries`, and `refetchQueries` against tagged and pattern-matched queries.

---

## [2.2.2]

### Changed
- **Unified Example Showcase:** Replaced fragmented sub-project examples with a single consolidated app under `example/`, featuring 7 categorized demo suites in `lib/demos/` (counter, reactivity, effects, scopes & DI, ZenQuery, offline sync, and case studies).
- **Standalone Quickstart:** Added `example/example.dart` — a minimal, single-file runnable counter that demonstrates the 3-step Zenify pattern for the pub.dev Example tab.
- **Documentation:** Updated all README and doc guide links to match the new example structure.

---

## [2.2.1]

### Fixed
- **`StatefulShellRoute` Navigation (Issue #11):** Fixed two framework-level bugs that caused tab navigation to freeze when using `ZenRoute` + `ZenView` inside `StatefulShellRoute.indexedStack`:
  - `_ZenViewElement` now overrides `update()` to call `rebuild(force: true)`, matching Flutter's standard `StatelessElement` contract. Without this, any `ZenView` subclass receiving updated constructor parameters from a parent rebuild would silently remain frozen.
  - `_ZenRouteState` now overrides `didUpdateWidget` to propagate `page` changes without re-initializing the `ZenModule` or disposing the active `ZenScope`.

---

## [2.2.0]


### Added
- **Global Query & Mutation Hooks (`Zen.isFetching`, `Zen.isMutating`):** Added top-level reactive getters and counters to `Zen` for effortless global status indicators:
  - `Zen.isFetching` & `Zen.activeFetches` (`RxInt`): Reactive hooks to detect in-flight queries across the app (ideal for top-level progress bars or app bar spinners).
  - `Zen.isMutating` & `Zen.activeMutations` (`RxInt`): Reactive hooks to detect in-flight mutations across the app (ideal for disabling action buttons or showing save overlays).
  - `ZenMutation.isMutatingKey(key)` & `ZenMutation.activeMutationsForKey(key)`: Query active in-flight mutation status for specific mutation keys.
  - `ZenQueryCache.isFetching(...)` & `ZenQueryCache.isFetchingCount(...)`: Filter active query fetch status by `queryKey`, `tag`, or custom `predicate`.
- **Memory-Bounded Infinite Queries (`ZenInfiniteQuery.maxPages`):** Added `maxPages` parameter to `ZenInfiniteQuery` to prevent unbounded memory growth during long scroll sessions. Automatically evicts oldest pages from the head during forward pagination or newest pages from the tail during backward pagination, while maintaining cursor continuity for seamless bidirectional refetching.

---

## [2.1.1]

### Fixed
- **Sequential Offline Mutation Replay:** Enforced strict FIFO ordering and stop-on-failure execution during offline mutation queue replay in `ZenMutationQueue`. Prevents out-of-order execution in order-sensitive workloads (such as chat sequences and transactions) when network connectivity drops or errors occur.
- **`ZenQueryConsumer` Instance Sharing:** Introduced reference-counted query instance resolution in `ZenQueryConsumer`. Multiple consumer widgets mounted with the exact same `queryKey` now share a single active `ZenQuery` instance, completely eliminating duplicate queries and transient dual in-flight fetches.
- **Cancellable Retry Delays:** Implemented `Completer`-based delay cancellation in `ZenQuery` and `ZenMutation`. Disposing or resetting a query/mutation during an active backoff window cancels the delay immediately. `dispose()` halts retrying and frees resources; `reset()` halts retrying and leaves the mutation in idle state, fully reusable.
- **`ZenMutationQueue` Subscription Leak:** `setNetworkStream` now stores and cancels the previous `StreamSubscription` before subscribing to a new stream. Calling `setNetworkStream` more than once (e.g. after a hot-restart or test re-init) no longer accumulates duplicate connectivity listeners.

---

## [2.1.0]

### Added
- `keepPreviousData` parameter added to `ZenQueryConsumer` to prevent loading flashes during pagination.
- `ZenQueryCache.prefetch` now returns a `Future<T?>` allowing awaiting of prefetch results.

### Fixed
- **Stack Overflow Fix:** Replaced recursive retries in `ZenMutation` and `ZenQuery` with iterative `while` loops to prevent stack overflow errors under high retry counts or spotty networks.
- **Retry Delay Reliability:** `_calculateRetryDelay` now correctly requires a non-nullable error parameter, eliminating a bug where `retryDelayFn` could receive the wrong exception fallback.
- **State Cleanups:** Removed orphaned internal state (e.g. `_retryAttempt` fields) for safer concurrent fetches.

---

## [2.0.0] — V2 Architecture
This release completes the architectural shift to fully tree-bound dependency injection. Every controller access is now **resolved via `BuildContext`** — the same model Flutter uses for `Theme`, `MediaQuery`, and `Navigator`. The result is multi-instance safety by construction, perfect test isolation with zero global teardown, and a mental model that transfers directly to how Flutter works.

> **Migration:** See [migration_v2_0_0.md](doc/migration_v2_0_0.md) for the full guide.  
> The mechanical change is adding a `controller` parameter to every `ZenView.build()` override.

### Breaking Changes

#### Architecture & lifecycle

- **`ZenRouteObserver` removed.** The V1 `NavigatorObserver`-based controller disposal has been removed. Use `ZenRoute` instead — it disposes its scope automatically when the widget leaves the tree, with zero manual registration required.
- **`ZenController.autoDispose` and `limited` workers removed.** These were trivially composable using `ever()` and `once()`.
- **`getResourceStats()['memory_overhead_estimate']` removed.** The hardcoded estimate was misleading without a real heap profiler.
- **`ZenService` now extends `ZenController`.** The standalone duplicate lifecycle implementation has been replaced. `ZenService` is now `abstract class ZenService extends ZenController {}`. Consumer code (`class MyService extends ZenService`) is unchanged. Removed: `ZenService.disposeAllServices()`, `ZenService.activeServiceCount`, `ZenService.getActiveServiceTypes()`, `ZenService._activeServices`, `ensureInitialized()`. Services now benefit from full `Rx` tracking and worker auto-disposal via the `ZenController` base. Use `Zen.reset()` in tests instead of `ZenService.disposeAllServices()`.

---

### The Three-Step Mental Model

```
REGISTER  →  Zen.registerModules([AppModule()])      app services — live for app lifetime
              ZenRoute(moduleBuilder: () => M())      route-level — standard for real apps
              ↳ scope.put<T>(T())  inside ZenModule   where controllers are actually created
              ZenProvider.create<T>(create: ...)      simple routes without a module

CONSUME   →  ZenView<T>                 extend — controller injected into build()
              ZenConsumer<T>            compose — inline builder, no inheritance
              context.controller<T>()  imperative — from any widget or callback

REACT     →  ZenObserver               Rx<T> — auto-rebuild on value change
              ZenUpdater<T>             update() — manual, ID-targeted rebuilds
              ZenQuery<T>               async — caching, loading, error, refetch
```

> **Key rule:** `ZenView` resolves from the nearest scope automatically. It doesn't matter whether the controller was registered via `ZenRoute`, `ZenProvider`, or `Zen.put` — consumption is always the same zero-boilerplate pattern.

---

#### Global API cleanup

| Removed | Replacement |
|---|---|
| `Zen.currentScope` / `setCurrentScope` / `resetCurrentScope` | `context.zenScope` (widget tree) or `Zen.rootScope` |
| `Zen.get<T>()` | `Zen.find<T>()` |
| `Zen.has<T>()` | `Zen.exists<T>()` |
| `Zen.remove<T>()` | `Zen.delete<T>()` |
| `Obx` widget | `ZenObserver` |

`Ref<T>` is removed entirely. It was a thin wrapper over `scope.find()` with no additional value.

#### `ZenWorkerHandle` renamed to `ZenWorker`

The handle returned by all `ZenWorkers.*` factory methods and `ZenController.*` worker methods is now named `ZenWorker`. Update any type annotations in your code:

```dart
// ❌ V1-style name (removed)
ZenWorkerHandle handle = ZenWorkers.ever(count, (_) => update());

// ✅ V2
ZenWorker worker = ZenWorkers.ever(count, (_) => update());
```

`ZenWorkerGroup` is unchanged.

#### `ZenDependencyAnalyzer` — REMOVED

`ZenDependencyAnalyzer` is removed. It contained only stubbed, non-functional implementations. There is no replacement.

#### `ZenConfig` — two flags removed

| Removed field | Reason |
|---|---|
| `checkForCircularDependencies` | No runtime implementation existed — the flag had no effect |
| `enableDependencyVisualization` | No runtime implementation existed — the flag had no effect |

The corresponding `configure()` parameters `circularDependencyCheck:` and `dependencyVisualization:` are also removed.

#### `ZenMetrics` — instrumentation methods and fields removed

The following methods were never called by the library itself (the counters they wrote to were always zero):

| Removed method | Removed field |
|---|---|
| `recordRxCreation()` | `totalRxValues` |
| `recordStateUpdate()` | `totalStateUpdates` |
| `recordProviderCreation()` | `totalProviders` |
| `recordEffectSuccess()` | `totalEffectRuns`, `totalEffectSuccesses`, `effectSuccessCounts` |
| `recordEffectFailure()` | `totalEffectFailures`, `effectFailureCounts` |

`getReport()` no longer includes a `state` or `effects` block (both were always zeros). The remaining API — `incrementCounter`, `recordCounterValue`, `startTiming`, `stopTiming`, `getAverageDuration`, `getReport`, `startPeriodicLogging`, `stopPeriodicLogging`, `reset` — is unchanged.

#### `ZenRoute` — scope resolution bug fixed

`ZenRoute` no longer mutates a global `Zen.currentScope` pointer on every push. Scope resolution is now:

1. Explicit `parentScope:` parameter
2. Nearest `ZenProvider` ancestor in the widget tree (`context.zenScope`)
3. `Zen.rootScope` — stable fallback for top-level routes

Sibling routes pushed via `Navigator.push` no longer silently inherit each other's scopes.

---

#### `ZenView.build()` — explicit `controller` parameter (required)

V1 provided the controller via a magic `controller` getter backed by a global static registry. V2 injects it as an explicit parameter — resolved from the nearest `ZenProvider` ancestor by the framework.

```dart
// ❌ V1 — magic getter, global registry
class CartPage extends ZenView<CartController> {
  @override
  Widget build(BuildContext context) {
    return Text('${controller.totalItems}');
  }
}

// ✅ V2 — explicit injection, compiler-enforced
class CartPage extends ZenView<CartController> {
  const CartPage({super.key});

  @override
  Widget build(BuildContext context, CartController controller) {
    return Text('${controller.totalItems}');
  }
}
```

The migration is mechanical: add `, CartController controller` to every `ZenView.build()` override.

#### `ZenScopeWidget` renamed to `ZenProvider`

The canonical provider widget is now `ZenProvider`. All usages of `ZenScopeWidget` must be renamed.

```dart
// ❌ V1
ZenScopeWidget.create<CartController>(create: () => CartController(), child: ...)

// ✅ V2
ZenProvider.create<CartController>(create: () => CartController(), child: ...)
```

#### `ZenControllerScope` — REMOVED (not deprecated)

`ZenControllerScope` conflated widget lifecycle with DI lifecycle — two concerns that must be kept separate. It is **removed entirely** in V2. Replace with `ZenProvider.create`:

```dart
// ❌ V1 — removed
ZenControllerScope<MyController>(
  create: () => MyController(),
  child: MyView(),
)

// ✅ V2
ZenProvider.create<MyController>(
  create: () => MyController(),
  child: const MyView(),
)
```

#### `initController` on `ZenView` — REMOVED

Per-instance self-owned controller via `initController` is removed. It tightly coupled widget and DI concerns. Use `ZenProvider.create` at the callsite instead:

```dart
// ❌ V1 — initController override (removed)
class ChatBubble extends ZenView<ChatBubbleController> {
  final String messageId;
  @override
  ChatBubbleController Function() get initController =>
      () => ChatBubbleController(messageId: messageId);
  ...
}

// ✅ V2 — provide at callsite
ZenProvider.create<ChatBubbleController>(
  create: () => ChatBubbleController(messageId: messageId),
  child: const ChatBubble(),
)
```

#### `_ZenViewRegistry` — deleted

The global `Map<Type, List<ZenController>>` static registry is gone entirely. There is nothing to migrate.

#### `ZenView.scope` property — removed

Scope association is done exclusively via `ZenProvider` in the widget tree.

#### `context.controller<T>()` — no global fallback

The global `Zen.findOrNull<T>()` fallback has been removed from `context.controller<T>()`. Resolution is **strictly tree-bound**. If no `ZenProvider` ancestor provides the type, `ZenControllerNotFoundException` is thrown with an actionable message.

---

### Controller Resolution (V2)

`ZenView` resolves its controller in this order:

1. **Nearest `ZenProvider` ancestor** — O(1) `InheritedWidget` lookup.
2. **`ZenControllerNotFoundException`** — thrown with a clear, actionable message if not found.

There is no global fallback. This is intentional — silent fallbacks to global state hide architectural mistakes.

---

### New

#### `ZenProvider.create<T>` — single-controller shorthand

The most common pattern (one controller per route) now has a dedicated constructor:

```dart
ZenProvider.create<CartController>(
  create: () => CartController(),
  child: const CartPage(),
)
```

#### `ZenUpdater<T>` — renamed from `ZenBuilder<T>`

`ZenBuilder<T>` is now `ZenUpdater<T>`. The name communicates the purpose: this widget rebuilds when `controller.update()` is called. `ZenBuilder` is **fully removed** — any remaining usage is a compile error.

#### `ZenConsumer<T>` — fixed and production-ready

`ZenConsumer` previously used global DI only. V2 fixes it to resolve via `context.controller<T>()` in `didChangeDependencies()` — proper `InheritedWidget` subscription semantics, scope-bound, fails fast.

---

### Performance

- **No global registry** — resolution is O(1) via Flutter's native `InheritedWidget` hash map.
- **Fewer allocations** — `ZenView` uses `ComponentElement` instead of `StatefulWidget`. Each view allocates 2 objects (Widget + Element) instead of 3 (Widget + Element + State).
- **`ZenUpdater` listener churn fixed** — `didChangeDependencies()` uses an `identical()` guard to avoid re-attaching listeners when the resolved controller hasn't changed.

---

### Bug Fixes

- **`ZenUpdater` silent failures** — now stores resolution errors and rethrows in `build()`, routing to `onError` if provided.
- **`ZenProvider` async init** — module init errors now surface via `FlutterError.reportError()` instead of being silently logged.
- **`ZenConsumer` fail-fast** — throws clearly when controller not found instead of silently degrading.

---

### Tests

**2,082 tests, all passing.** Test suite fully migrated to V2 patterns — no global `Zen.put` for UI controllers in any widget test.

---

### Migration Checklist

```bash
# Find all ZenView.build() overrides that need updating:
grep -rn "Widget build(BuildContext context)" lib/ --include="*.dart"
```

1. Add `, T controller` parameter to every `ZenView.build()` override
2. Replace `ZenScopeWidget` → `ZenProvider` (and `ZenScopeWidget.create` → `ZenProvider.create`)
3. Replace `ZenControllerScope` → `ZenProvider.create` (removed, must migrate)
4. Remove `initController` overrides → move controller creation to `ZenProvider.create` at callsite
5. Replace `ZenBuilder` → `ZenUpdater` (**required** — `ZenBuilder` is fully removed, will not compile)
6. `dart analyze` → confirm 0 errors
7. `flutter test` → confirm all tests pass

[Full migration guide →](doc/migration_v2_0_0.md)

---

## [1.11.0]

### Fixed

- **`ZenView` multi-instance registry** — replaced the flat `Map<Type, ZenController>` registry
  with a **stack-based registry** (`Map<Type, List<ZenController>>`). Each `ZenView` instance
  now pushes its controller on mount and pops on dispose. The `controller` getter uses `peek()`
  to always return the innermost (most recently mounted) instance — analogous to Flutter's own
  `InheritedWidget` nearest-ancestor semantics. This fixes state-bleed when navigating between
  multiple instances of the same page type (e.g., navigating to `CartPage` twice in the back stack).

- **`ZenRoute` scope unification** — `ZenRoute` previously maintained its own private
  `_ZenScopeProvider` `InheritedWidget` alongside the canonical one in `ZenScopeWidget`. These
  are now unified: `ZenRoute` uses the shared `ZenScopeProvider` and `context.zenScope` extension
  from `zen_scope_widget.dart`. Eliminates a source of duplicate scope discovery logic.

- **`ZenBuilder` import** — fixed import in `zen_builder.dart` which was incorrectly depending on
  `zen_route.dart`'s private scope provider rather than the canonical `zen_scope_widget.dart`.

- **`context.controller<T>()` resolution** — the `ZenViewContextExtensions.controller<T>()`
  method previously had a redundant step that looked up the internal `_ZenViewRegistry`. Removed.
  Resolution is now purely widget-tree-bound: nearest `ZenScope` → global `Zen.findOrNull<T>()`.
  This makes `context.controller<T>()` 100% multi-instance safe with no global registry involved.

### Improved

- **`ZenScopeProvider`** — moved from public export to implementation-internal. It was always
  an implementation detail (the `InheritedWidget` backing `ZenScope`) and was never documented
  for direct use. Users who need it can still access it via a direct import but it is no longer
  part of the default package surface.


- **`doc/v2_architecture_design.md`** — added architectural design document capturing the
  rationale for current V1.x fixes and the full V2 breaking-change roadmap (`ZenView` injected
  build, `ZenConsumer<T>`, `ZenScopeWidget`-as-canonical-provider). Serves as the reference for
  V2 development.

---

## [1.10.4]

### Added

- **`RxList.assignAll()`** — convenience method to replace all elements in a reactive list in a single call. Also adds `tryAssignAll()` for explicit error-handling.

### Improved

- **`ZenStorage` documentation** — clarified that `write()`/`read()` pass a plain `Map<String, dynamic>`, not a JSON-encoded string. Added a copy-paste Drift/SQLite adapter recipe alongside the existing SharedPreferences example.
- **`ZenQueryConfig.fromJson` / `toJson` documentation** — clarified that these work with `Map<String, dynamic>` directly, making Drift's `toMap()`/`fromMap()` plug in without any extra JSON encoding step.

---

## [1.10.3]

### Added

- **`ZenQueryConfig.retryWhenOnline`** — network-aware retry pausing. When `true`, a query that exhausts
  all its retry attempts while the device is offline (or goes offline mid-retry) enters `paused`
  (`fetchStatus = ZenQueryFetchStatus.paused`) instead of the usual `error` state. It is automatically
  registered in an internal retry queue and restarts a **fresh, full retry cycle** (with exponential
  backoff) the moment connectivity returns — no manual `invalidate()` or `refetch()` required.

  ```dart
  // Query silently waits for connectivity and self-heals on reconnect
  final query = ZenQuery<User>(
    queryKey: 'user:me',
    fetcher: (_) => api.getMe(),
    config: ZenQueryConfig(
      retryCount: 3,
      retryWhenOnline: true, // NEW
    ),
  );
  ```

  Key behaviours:
  - **Stale cache preserved**: if the query already has data, it returns the cached value while paused.
  - **Multiple queries**: all queued queries are drained atomically when connectivity returns.
  - **Disabled queries**: skipped at drain time if `enabled = false`.
  - **Dispose safety**: disposed queries are automatically cleaned up from the queue.
  - **Off by default**: `retryWhenOnline: false` preserves the existing error-on-exhaustion behaviour.

---

## [1.10.2]

### Added

- `ZenInfiniteQuery.maxPages` — memory safety limit for infinite scrolling. Automatically evicts older pages from RAM when users scroll deeply, while preserving the exact cursors needed for seamless bi-directional refetching.
- `ZenMutation.anyMutating` & `ZenMutation.activeMutations` — global tracking hooks. Perfect for showing universal loading indicators or disabling navigation while mutations are actively in-flight anywhere in the app.

---

## [1.10.1]

### Added

- **`scope.require<T>({String? tag})`** — idiomatic throwing dependency lookup on `ZenScope`.
  This is the one genuinely new addition. `scope.find<T>()` is nullable (returns `T?`), which
  means `scope.find<T>()!` is a silent footgun. `scope.require<T>()` is the non-nullable,
  throwing form that surfaces a `ZenDependencyNotFoundException` with the missing type name,
  scope name, tag, and a copy-paste registration suggestion.

  ```dart
  // ❌ Before — NPE crash, no diagnostic context
  final svc = scope.find<AuthService>()!;

  // ✅ After — ZenDependencyNotFoundException with actionable message
  final svc = scope.require<AuthService>();
  ```

  > **Note**: `Zen.find<T>()` (global API) already throws when missing — it behaves like
  > `Get.find<T>()`. The new `require<T>()` is only on `ZenScope` where `find` is nullable.

- **`ZenQueryConsumer<T>`** — self-contained widget that creates, fetches, and renders a
  `ZenQuery` with no controller or module boilerplate. The `useQuery` equivalent for Zenify.

  ```dart
  // No controller. No module. One widget.
  ZenQueryConsumer<User>(
    queryKey: 'user:123',
    fetcher: (_) => api.getUser(123),
    data: (user) => UserProfile(user),
    loading: () => const CircularProgressIndicator(),
    error: (err, retry) => ErrorView(err, onRetry: retry),
  )
  ```

  Supports all `ZenQueryBuilder` features: `initialData`, `config`, `showStaleData`,
  `autoFetch`, and dynamic `queryKey` changes (disposes the old query, creates a new one).

### Docs Updated

- `doc/hierarchical_scopes_guide.md` — `ZenModule.register` examples updated to `scope.require<T>()`.
- `doc/real_world_patterns.md` — `NetworkModule` and `AuthModule` examples updated to `scope.require<T>()`.
- `doc/migration_guide.md` — DI section clarifies that `Zen.find<T>()` already throws like `Get.find<T>()`, and introduces `findOrNull<T>()` as the explicit nullable escape hatch.

### Tests

- `test/di/zen_require_test.dart` — 21 tests: `scope.require<T>()` happy path (untagged, tagged, hierarchical, lazy), error path (exception type, type name, scope name, tag, suggestion), parity with `findRequired<T>()`, disposed scope, and `Zen.find<T>()` throwing behaviour.
- `test/widgets/zen_query_consumer_test.dart` — 14 widget tests: happy path, `initialData`, loading state (custom + default), error state (custom + default + retry), idle state, `queryKey` change, disposal, config passthrough, typed generics, and barrel export smoke test.

---

## [1.10.0]

### Added
- `ZenInfiniteQuery.when()` — declarative builder for infinite-scroll UI. Handles all states (loading, error, data, loadingMore, empty) with optional `footer` slot for a "load more" trigger.
- `ZenMutation.when()` — reactive mutation state builder using `AnimatedBuilder` + `Listenable.merge`. Covers idle, loading, success, and error states with full type parameters.
- `doc/gorouter_guide.md` — comprehensive guide for integrating `ZenRoute` with GoRouter, covering nested routes, auth guards, and scope lifecycle.
- Codecov badge in README.

### Bug Fixes
These bugs were uncovered through the new test suite ("coverage-driven debugging"). All are fixed in this release.

- **`RxTransformations.skip()` never updated after creation** — the closure returned `null` without accessing `value`, so the source `Rx` was never registered as a dependency. The computed was permanently dead and would never re-evaluate when the source changed. Fixed by always accessing `value` before branching.
- **`RxTransformations.take()` lost its dependency after exhaustion** — same root cause. Fixed for consistency.
- **`RxTimingExtensions.take/skip` caused API-wide ambiguity** — `RxTimingExtensions` defined callback-style `take(int, callback)` and `skip(int, callback)` on `Rx<T>`, conflicting with `RxTransformations.take(int)` and `.skip(int)`. Dart could not resolve either name. **Renamed** to `takeFirst` / `skipFirst` — consistent with Flutter's `firstWhere`/`firstOrNull` pattern.
- **`RxTimingExtensions.map/where` caused API-wide ambiguity** — `RxTimingExtensions` defined callback-style `map(transformer, callback)` and `where(condition, callback)` on `Rx<T>`, conflicting with `RxComputedExtensions.map` / `.where` which both return computed values. **Renamed** to `listenMapped(transformer, callback)` and `listenWhere(condition, callback)` — the `listen*` prefix makes the side-effect callback intent explicit and unambiguous.
- **`RxMapExtensions.update()` was unreachable dead code** — `Rx<T>` has a class-level `update(T Function(T) updater)` that always shadows the extension method `update(K key, V Function(V), ...)`. Users could never call the map-keyed version. **Removed**; use `tryUpdate(key, fn)` directly.
- **`RxTransformations.whereNotNull()` caused ambiguity for nullable types** — conflicted with `RxNullableTransformations.whereNotNull()`. **Removed** from `RxTransformations<T>`; `RxNullableTransformations<T>.whereNotNull()` is the correct location.
- **`ZenTestMode.mockAll()` silently registers under `dynamic` (breaking change documented)** — calling `Zen.put(instance)` where `instance` is typed as `dynamic` loses the generic type parameter `T` to type erasure. All mocks were registered under `dynamic` instead of the intended interface type, making `Zen.find<T>()` always return `null` regardless of what was mocked. **Deprecated** with a clear runtime warning explaining the bug. Use chained `.mock<T>()` calls instead.
- **`ZenModuleRegistry` dead code removed** — the missing-dependency guard in `registerModules` was unreachable because `_collectAllDependencies()` already recursively resolves all transitive dependencies before the check was reached. Removed to prevent misleading error messages.
- **`ZenController.autoDispose<T>()` did not dispose handle on error** — if the callback threw an exception, the handle was orphaned. It now calls `handle.dispose()` in the catch block, consistent with the no-leak guarantee.
- **`ZenController.limited<T>()` did not dispose handle on error** — same issue. Now disposes on callback exception.

### Tests
- **Comprehensive Test Coverage**: Over **2,120+ unit and widget tests** validating core logic, widget interactions, garbage collection, and strict state invariants. Line test coverage has reached **>95.0%** overall!

### Big Fixes & Minor Tweaks

*   **Fixed Lifecycle Hook Warnings**: Resolved `mustCallSuper` lint warnings within ZenController's `onInit` and `onReady` hooks, ensuring developers properly chain initialization methods.
*   **Widget Testing Stability**: Fixed pending timer exceptions during test disposal by ensuring immediate flush of garbage collection timers within Widget tests affecting `ZenQueryBuilder`, `ZenInfiniteQuery.when()`, and cache operations.

### Dead Code Audit
As part of the final push for test coverage, we removed/ignored non-reachable safety pathways:
*   **Scope clearAll fallback**: `// coverage:ignore-line` added to the error catch inside `clearAll` since `dispose` completely swallows exceptions within ZenScope's controller array cleanup phase.  
*   **ControllerScope key update**: Standard Flutter validation (`Widget.canUpdate` verifies identical keys) effectively prevents instances with different keys from executing `didUpdateWidget`. Thus, key differences trigger complete teardowns via widget replacement rather than widget updates. This redundant internal key check inside `ZenControllerScope.didUpdateWidget` has been marked with `// coverage:ignore`.

---

## [1.9.1]

### Added
- `ZenQuery.when()` — declarative shorthand for `ZenQueryBuilder`. Supports `data`, `loading`, `error`, and `idle` builders.
- `tool/migrate_from_getx.dart` — migration script that auto-converts GetX code to Zenify (imports, controllers, `.obs` → `.obs()`, DI calls, widgets, `permanent:` → `isPermanent:`). Flags navigation, workers, and other patterns for manual review.
- GitHub Actions CI workflow (`flutter test`, `dart analyze`, format check)
- GetX migration guide (`doc/migration_guide.md`) complete rewrite with verified API examples
- README callout for GetX developers linking to the migration guide

---

## [1.9.0]

### Added
- `tags` parameter on `ZenQuery` for group-based cache management
- `ZenQueryCache.invalidateQueriesByTag(tag)` and `refetchQueriesByTag(tag)`
- `ZenQueryCache.invalidateQueriesByPattern(pattern)` and `refetchQueriesByPattern(pattern)` — supports glob-style `*` wildcards
- `ZenQueryCache.getQueriesByTag(tag)` and `getKeysByTag(tag)` for tag inspection
- `InMemoryStorage` — a built-in zero-dependency `ZenStorage` adapter for testing and ephemeral storage
- Warning log when a wildcard pattern matches all queries (e.g. `'*'`)

---

## [1.8.0]

### Breaking Changes
- Removed `ZenInspectorOverlay` widget. Remove the wrapper from your app — `Zen.init(registerDevTools: true)` continues to work as before.

```dart
// Before
runApp(ZenInspectorOverlay(child: MyApp()));

// After
runApp(MyApp()); // DevTools integration unchanged
```

### Changed
- DevTools UI moved to a separate optional package: `zenify_devtools_extension`
- Core package is ~25MB smaller as a result

---

## [1.7.0]

### Added
- Flutter DevTools extension with 3-tab inspector: Scope Inspector, Query Cache Viewer, Metrics Dashboard
- `ZenServiceExtensions` class for VM Service Protocol integration
- Automatic service extension registration via `Zen.init(registerDevTools: true)` in debug builds
- Zero performance impact in release builds

---

## [1.6.6]

### Added
- `ZenException` base class with compact (default) and verbose (`ZenConfig.verboseErrors = true`) error formatting
- Specific exception types: `ZenDependencyNotFoundException`, `ZenCircularDependencyException`, `ZenDisposedScopeException`, `ZenScopeNotFoundException`, `ZenControllerNotFoundException`, `ZenControllerDisposedException`, `ZenOfflineException`, `ZenQueryException`, `ZenMutationException`, `ZenModuleException`, `ZenLifecycleException`, `ZenRouteException`
- `ZenLogger.logException(e)` for formatted exception output
- `ZenConfig.verboseErrors` toggle

---

## [1.6.5]

### Added
- "Pending Mutations" card in DevTools Stats View
- `ZenMutationQueue.pendingCount` and `pendingJobs` for debugging
- Visual offline queue status indicator in DevTools

---

## [1.6.4]

### Added
- `ZenObserver` — alias for `Obx` widget
- `scope.get<T>()` — alias for `scope.find<T>()`
- `scope.remove<T>()` — alias for `scope.delete<T>()`
- `scope.has<T>()` — alias for `scope.exists<T>()`

---

## [1.6.3]

### Added
- `Zen.get<T>()` — alias for `Zen.find<T>()`
- `Zen.remove<T>()` — alias for `Zen.delete<T>()`
- `Zen.has<T>()` — alias for `Zen.exists<T>()`
- `Zen.queryCache` — shorthand for `ZenQueryCache.instance`

---

## [1.6.2]

### Breaking Changes
- `OptimisticMutation` renamed to `ZenMutation` (helpers are now static methods)
- `listAdd` → `listPut`, `listUpdate` → `listSet`, `add` → `put`, `update` → `set`

```dart
// Before
OptimisticMutation.listAdd<Post>(queryKey: 'posts', mutationKey: 'create', mutationFn: ...)

// After
ZenMutation.listPut<Post>(queryKey: 'posts', mutationFn: ...) // mutationKey auto-generated
```

### Changed
- `mutationKey` is now optional; auto-generated from `queryKey` if omitted

---

## [1.6.1]

### Added
- `ZenMutation.listPut<T>`, `listSet<T>`, `listRemove<T>` — optimistic list helpers with automatic rollback
- `ZenMutation.put<T>`, `set<T>`, `remove()` — optimistic single-value helpers

---

## [1.6.0]

### Added
- `ZenStorage` interface for pluggable persistence backends (SharedPreferences, Hive, SQLite, etc.)
- Auto-hydration: queries load cached data from storage on startup
- Offline mutation queue: mutations triggered while offline are queued and replayed on reconnect
- `ZenQueryCache.setQueryData()` for function-based optimistic cache updates
- `NetworkMode` enum: `online`, `offlineFirst`, `always`
- `example/lib/demos/06_offline_and_sync` — full offline-first example app

---

## [1.5.0]

### Breaking Changes
- `refetchOnMount`, `refetchOnFocus`, `refetchOnReconnect` changed from `bool` to `RefetchBehavior` enum

```dart
// Before
ZenQueryConfig(refetchOnMount: true)

// After
ZenQueryConfig(refetchOnMount: RefetchBehavior.ifStale)
// New option: RefetchBehavior.always — force refetch regardless of staleness
```

### Added
- `RefetchBehavior.always` for real-time/critical data use cases
- `ZenQueryConfig.retryDelayFn` — custom function for error-aware retry delays

---

## [1.4.4]

### Fixed
- `ZenInspectorOverlay` crashes when used without a `Scaffold` — replaced `ScaffoldMessenger` with internal toast system
- Layout overflows and data preview scrolling in inspector

---

## [1.4.3]

### Fixed
- `invalidate()` now automatically refetches active queries (previously only marked stale)

---

## [1.4.2]

### Changed
- Removed unnecessary type parameter from `ZenQueryClient.getQueryDefaults()`

---

## [1.4.1]

### Added
- `ZenQueryClient` and `ZenQueryClientOptions` for managing global query defaults
- `ZenQueryConfig.copyWith()` for partial config overrides

---

## [1.4.0]

### Added
- `pause()` and `resume()` methods on `ZenQuery` and `ZenStreamQuery`
- `ZenQueryConfig.autoPauseOnBackground` and `refetchOnResume`
- `ZenQueryCache.getAllQueries()` for lifecycle management
- Exponential backoff: `maxRetryDelay`, `retryBackoffMultiplier`, `retryWithJitter`

### Breaking Changes
- `ZenStreamQuery` now defaults to `autoPauseOnBackground: false` (was `true` in 1.3.x)

```dart
// To restore previous behavior
ZenStreamQuery(config: ZenQueryConfig(autoPauseOnBackground: true))
```

---

## [1.3.6]

### Fixed
- `Zen.reset()` no longer requires `testWidgets()` — works in plain `test()` blocks
- `ZenLifecycleManager` handles missing `WidgetsBinding` in test environments gracefully

---

## [1.3.5]

### Changed
- Restructured README and documentation for clarity
- Added `doc/real_world_patterns.md`

---

## [1.3.4]

### Changed
- Fixed `createController` syntax in all documentation
- Rewrote `state_management_patterns.md` with clearer examples

---

## [1.3.3]

### Fixed
- 1-pixel `RenderFlex` overflow in `ZenInspectorOverlay` on iOS/Android with no dependencies
- Improved overlay positioning with explicit `Positioned.fill`

---

## [1.3.2]

### Added
- `ZenInspectorOverlay` — in-app debug overlay with real-time scope hierarchy, query cache, and performance stats

---

## [1.3.1]

### Added
- Automatic query tracking: queries created in `onInit()` are automatically disposed when the controller closes — no `onClose()` boilerplate required

---

## [1.3.0]

### Changed
- Internal architecture refactoring: replaced `ZenScopeManager` (541 lines) and `ZenScopeStackTracker` with a single `Zen.currentScope` navigation bridge (~80% reduction in scope management code)
- `ZenRoute` reduced from 526 to 336 lines

### Added
- `parentScope` parameter on `ZenRoute` for explicit scope control

### Breaking Changes
- None. All public APIs unchanged.

---

## [1.2.3]

### Fixed
- `ZenStreamQuery` now pauses on `inactive` and `hidden` app states (web tab switching)
- Lifecycle events (`onPause`, `onResume`) now fire correctly when query is not registered in DI

---

## [1.2.2]

### Changed
- Expanded `zen_query` example app with additional features

---

## [1.2.1]

### Added
- `ZenInfiniteQuery.getPreviousPageParam()` and `fetchPreviousPage()` for bidirectional pagination
- `hasPreviousPage` and `isFetchingPreviousPage` reactive properties
- Call-time callbacks on `mutate()`: `onSuccess`, `onError`, `onSettled`
- `placeholderData` in `ZenQueryConfig` — temporary initial data that doesn't persist to cache
- `keepPreviousData` on `ZenQueryBuilder` and `ZenStreamQueryBuilder` to prevent flash-of-loading on key changes

---

## [1.2.0]

### Added
- `ZenStreamQuery` — reactive wrapper for `Stream<T>` with lifecycle management and optimistic updates
- `ZenStreamQueryBuilder` widget

### Changed
- Folder restructure: builders moved to `lib/widgets/builders/`, query internals to `lib/query/core|logic|extensions/`
- `import 'package:zenify/zenify.dart'` is unaffected

---

## [1.1.9]

### Added
- `ZenStorage` interface (foundation for 1.6.0 offline engine)
- `persist`, `fromJson`, `toJson`, `storage` options on `ZenQueryConfig`
- Auto-hydration from storage on query initialization

---

## [1.1.8]

### Breaking Changes
- Fetcher signature now requires a `ZenCancelToken` parameter

```dart
// Before
fetcher: () => api.getData()

// After
fetcher: (_) => api.getData()
```

### Added
- `ZenCancelToken` for platform-agnostic request cancellation
- Automatic cancel on dispose and on re-trigger (prevents stale data race conditions)

---

## [1.1.7]

### Added
- Smart refetching: stale queries auto-refetch on app resume and network reconnect
- `ZenQueryConfig.refetchOnFocus` and `refetchOnReconnect`
- `Zen.setNetworkStream()` for connectivity integration

### Changed
- App lifecycle observation centralized to `ZenLifecycleManager` (single observer)

---

## [1.1.6]

### Added
- `enabled` parameter and `RxBool enabled` property on `ZenQuery` for dependent queries
- `ZenQueryCache.instance.prefetch()` for pre-loading data without creating listeners

---

## [1.1.5]

### Added
- `ZenQuery.select()` — derived queries that only update when specific data changes

---

## [1.1.4]

### Added
- `ZenInfiniteQuery` for paginated lists and infinite scrolling
- `queryKey` now accepts `Object` (including `List`) in addition to `String`

---

## [1.1.3]

### Added
- `ZenMutation` for reactive write operations (create, update, delete)
- Lifecycle hooks: `onMutate`, `onSuccess`, `onError`, `onSettled`
- `ZenQueryCache.invalidateQuery()` integration pattern

---

## [1.1.2]

### Added
- `ZenScopeQueryExtension`: `scope.putQuery<T>()` and `scope.putCachedQuery<T>()`

---

## [1.1.1]

### Added
- `scope` parameter on `ZenQuery` for automatic disposal with scope lifecycle
- `ZenQueryCache.invalidateScope()`, `refetchScope()`, `clearScope()`, `getScopeQueries()`, `getScopeStats()`

---

## [1.1.0]

### Added
- `ZenQuery` — async state management with caching, deduplication, retries, and background refetch
- `ZenQueryBuilder` — reactive widget with loading/error/success states and SWR pattern
- `ZenQueryCache` — global cache manager with invalidation and memory management

---

## [1.0.1]

### Added
- `doc/testing_guide.md`

### Changed
- Removed `Zen.putFactory()` — use `Zen.putLazy(..., alwaysNew: true)` instead
- Route and controller lifecycle events now use `logInfo()` level

### Fixed
- `ZenScope.put()` default parameter handling
- Factory cleanup logic in scope disposal

---

## [1.0.0]

### Breaking Changes
- `EagerRef`, `LazyRef`, `ControllerRef`, `ZenRef` replaced by a single `Ref<T>`
- `.put()`, `.asRef()`, `.register()` extension methods removed — use `Zen.put()`
- `Zen.putFactory()` removed — use `Zen.putLazy(..., isPermanent: false)`
- Debug methods moved to `ZenDebug` class: `ZenDebug.dumpScopes()` etc.

### Added
- `Ref<T>` universal reference with `call()` shorthand
- Improved `ZenBuilder` with proper DI cleanup and ownership tracking

---

## [0.6.3]

### Added
- `ZenEnvironment.productionVerbose` environment preset
- `ZenConfig.shouldLogRoutes` and `shouldLogNavigation` helpers

---

## [0.6.2]

### Fixed
- Inverted logic in `shouldLog()` causing logs to appear when suppressed
- Rx tracking logs now respect `ZenConfig.enableRxTracking`

---

## [0.6.1]

### Breaking Changes
- `enableDebugLogs` replaced by `ZenLogLevel` enum: `none`, `error`, `warning`, `info`, `debug`, `trace`

### Added
- `ZenEnvironment` enum for type-safe environment configuration: `production`, `staging`, `development`, `debug`, `trace`, `test`

---

## [0.6.0]

### Breaking Changes
- `ZenController.onDispose()` → `onClose()`
- `ZenService.onDelete()` → `onClose()`
- `ZenScope.put()` parameter `permanent` → `isPermanent`

### Added
- Automatic `ZenService` disposal when its scope disposes

---

## [0.5.5]

### Added
- `ZenService` base class with `onInit` and `onClose` lifecycle hooks

---

## [0.5.4]

### Changed
- Updated pub.dev example application

---

## [0.5.3]

### Fixed
- Linting, formatting, and analysis issues for pub.dev score compliance

---

## [0.5.2]

### Changed
- Updated package topics for better pub.dev discoverability

---

## [0.5.1]

### Fixed
- Deprecated `RadioListTile` API usage — migrated to `RadioGroup` widget

---

## [0.5.0]

Initial pub.dev release.

---

## [0.4.1]

### Changed
- README and package metadata improvements for pub.dev

### Fixed
- `const` keyword consistency across codebase
- Documentation path corrections (`docs/` → `doc/`)

---

## [0.4.0]

### Breaking Changes
- `ZenModulePage` renamed to `ZenRoute`

### Added
- `ZenModule` base class and comprehensive module system
- `ZenRoute` widget for module-based dependency injection
- `ZenConsumer` widget for dependency access without rebuild
- Stack-based scope tracking and automatic lifecycle management

---

## [0.3.0]

### Added
- `RxResult<T>` for success/failure error handling patterns
- `RxComputed` for automatic dependency tracking
- `RxFuture` for reactive async operations
- Circuit breaker pattern for resilient reactive operations
- Batch operations and bulk updates for collections

---

## [0.2.0]

### Added
- `ZenConsumer` widget with automatic caching

---

## [0.1.9]

### Added
- Memory leak detection test suite
- Dependency resolution benchmark suite

---

## [0.1.8]

### Added
- `ZenView` base class for automatic controller management in pages

---

## [0.1.7]

### Changed
- `lookup` renamed to `find`

### Added
- `findOrNull()` for non-throwing dependency lookup
- `EagerRef` and `LazyRef` reference types

---

## [0.1.6]

### Added
- `ZenLogger` system with `debug`, `warning`, `error` levels
- Comprehensive DI test suite

---

## [0.1.5]

### Added
- Hierarchical scope system
- Circular dependency detection
- Module/binding system for organized registration
- Lazy initialization support

---

## [0.1.4]

### Added
- Generic type constraints on `RxList<E>`, `RxMap<K,V>`, `RxSet<E>`
- `ControllerRef<T>` typed provider references

---

## [0.1.3]

### Added
- `ZenEffect` for async operations with loading states
- Worker compatibility improvements

---

## [0.1.2]

### Fixed
- Minimum Dart SDK updated to 2.19.0
- Deprecated `IndexError` usage
- Collection type safety in `RxList`, `RxMap`, `RxSet`

---

## [0.1.1]

Initial release — reactive state, controller lifecycle management, route-based disposal.