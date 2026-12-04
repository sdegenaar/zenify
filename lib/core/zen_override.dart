// lib/core/zen_override.dart
import 'zen_scope.dart';

/// Declarative dependency override for `ZenContainer` and `ZenRootScope`.
///
/// Overrides intercept registrations (`put` / `putLazy`) across the container's
/// root scope and all child scopes (`ZenRoute`, `ZenProvider`, `ZenModule`),
/// making it effortless to inject fakes or mocks in tests without modifying
/// production modules.
///
/// Example:
/// ```dart
/// ZenRootScope(
///   modules: [AppModule()],
///   overrides: [
///     ZenOverride.value<ApiClient>(FakeApiClient()),
///     ZenOverride.lazy<PaymentGateway>(() => FakePaymentGateway()),
///   ],
///   child: const MyApp(),
/// )
/// ```
sealed class ZenOverride<T> {
  /// Optional tag to match tagged dependency registrations.
  final String? tag;

  /// Optional permanence flag for the overridden registration.
  final bool? isPermanent;

  const ZenOverride._({this.tag, this.isPermanent});

  /// Override dependency [T] (and optional [tag]) with an eager [value].
  static ZenOverride<T> value<T>(
    T value, {
    String? tag,
    bool? isPermanent,
  }) =>
      _ZenValueOverride<T>(
        value,
        tag: tag,
        isPermanent: isPermanent,
      );

  /// Override dependency [T] (and optional [tag]) with a lazy [factory].
  ///
  /// Set [alwaysNew] to `true` to invoke [factory] on every lookup.
  static ZenOverride<T> lazy<T>(
    T Function() factory, {
    String? tag,
    bool isPermanent = false,
    bool alwaysNew = false,
  }) =>
      _ZenLazyOverride<T>(
        factory,
        tag: tag,
        isPermanent: isPermanent,
        alwaysNew: alwaysNew,
      );

  /// Exact dependency type targeted by this override.
  Type get targetType => T;

  /// Internal key matching `(Type, tag)` lookup keys.
  String get overrideKey => tag != null ? '${T.toString()}:$tag' : T.toString();

  /// Register this override directly into [scope], bypassing override interception.
  void registerDirect(ZenScope scope);

  /// Resolve or install this override when `scope.put<T>(...)` is intercepted.
  T resolvePut(ZenScope scope);

  /// Install this override when `scope.putLazy<T>(...)` is intercepted.
  void resolvePutLazy(ZenScope scope);
}

final class _ZenValueOverride<T> extends ZenOverride<T> {
  final T value;

  const _ZenValueOverride(
    this.value, {
    super.tag,
    super.isPermanent,
  }) : super._();

  @override
  void registerDirect(ZenScope scope) {
    scope.putDirect<T>(
      value,
      tag: tag,
      isPermanent: isPermanent,
    );
  }

  @override
  T resolvePut(ZenScope scope) {
    // If already reachable in this scope hierarchy (e.g. via rootScope),
    // skip registering the overridden instance in the child scope so
    // child scope disposal never disposes the shared override value.
    final existing = scope.findOrNull<T>(tag: tag);
    if (existing != null) {
      return existing;
    }
    return scope.putDirect<T>(
      value,
      tag: tag,
      isPermanent: isPermanent,
    );
  }

  @override
  void resolvePutLazy(ZenScope scope) {
    if (scope.exists<T>(tag: tag)) {
      return;
    }
    scope.putDirect<T>(
      value,
      tag: tag,
      isPermanent: isPermanent,
    );
  }
}

final class _ZenLazyOverride<T> extends ZenOverride<T> {
  final T Function() factory;
  final bool alwaysNew;

  const _ZenLazyOverride(
    this.factory, {
    super.tag,
    bool super.isPermanent = false,
    this.alwaysNew = false,
  }) : super._();

  @override
  void registerDirect(ZenScope scope) {
    scope.putLazyDirect<T>(
      factory,
      tag: tag,
      isPermanent: isPermanent ?? false,
      alwaysNew: alwaysNew,
    );
  }

  @override
  T resolvePut(ZenScope scope) {
    final existing = scope.findOrNull<T>(tag: tag);
    if (existing != null) {
      return existing;
    }
    registerDirect(scope);
    return scope.find<T>(tag: tag);
  }

  @override
  void resolvePutLazy(ZenScope scope) {
    if (scope.exists<T>(tag: tag)) {
      return;
    }
    registerDirect(scope);
  }
}
