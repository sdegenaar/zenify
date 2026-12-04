// lib/core/zen_container_observer.dart
import 'zen_scope.dart';
import '../query/logic/zen_query.dart';
import '../query/logic/zen_stream_query.dart';
import '../query/logic/zen_mutation.dart';

/// Structured observability hook for a `ZenContainer` / `ZenRootScope`.
///
/// Subclass [ZenContainerObserver] and override only the lifecycle or error
/// callbacks you need (e.g., forwarding query/mutation errors to Crashlytics or
/// Sentry, or tracking scope/DI activity in analytics).
///
/// Example:
/// ```dart
/// class CrashlyticsObserver extends ZenContainerObserver {
///   @override
///   void onQueryError(ZenQuery query, Object error, StackTrace stackTrace) {
///     crashlytics.recordError(error, stackTrace, reason: query.queryKey);
///   }
///
///   @override
///   void onMutationError(
///     ZenMutation mutation,
///     Object error,
///     StackTrace stackTrace,
///   ) {
///     crashlytics.recordError(error, stackTrace, reason: mutation.mutationKey);
///   }
/// }
/// ```
abstract class ZenContainerObserver {
  const ZenContainerObserver();

  /// Called when a new [ZenScope] is created inside the observed container.
  void onScopeCreated(ZenScope scope) {}

  /// Called when a [ZenScope] inside the observed container is disposed.
  void onScopeDisposed(ZenScope scope) {}

  /// Called when a dependency of type [type] is registered in [scope].
  void onDependencyRegistered(
    ZenScope scope,
    Type type,
    Object? instance, {
    String? tag,
  }) {}

  /// Called when a dependency of type [type] is deleted from [scope].
  void onDependencyDeleted(
    ZenScope scope,
    Type type, {
    String? tag,
  }) {}

  /// Called when a [ZenQuery] (or `ZenInfiniteQuery`) in the observed container fails after retries.
  void onQueryError(ZenQuery query, Object error, StackTrace stackTrace) {}

  /// Called when a [ZenStreamQuery] in the observed container emits a stream or subscription error.
  void onStreamQueryError(
    ZenStreamQuery query,
    Object error,
    StackTrace stackTrace,
  ) {}

  /// Called when a [ZenMutation] in the observed container fails after retries.
  void onMutationError(
    ZenMutation mutation,
    Object error,
    StackTrace stackTrace,
  ) {}
}
