import 'dart:async';
import '../../controllers/zen_controller.dart';
import '../../core/zen_scope.dart';
import '../core/zen_cancel_token.dart';
import '../core/zen_query_config.dart';
import '../core/zen_query_enums.dart';
import '../logic/zen_infinite_query.dart';
import '../logic/zen_mutation.dart';
import '../logic/zen_query.dart';
import '../logic/zen_stream_query.dart';

/// Explicit auto-tracked query & mutation factories on [ZenController].
///
/// Guarantees automatic disposal with the owning controller regardless of whether
/// the query/mutation is initialized eagerly in `onInit()` or lazily in a
/// `late final` field read for the first time during `build()`.
///
/// Example:
/// ```dart
/// class UserController extends ZenController {
///   late final userQuery = query<User>(
///     queryKey: 'user:current',
///     fetcher: (token) => api.getCurrentUser(cancelToken: token),
///   );
///
///   late final updateProfile = mutation<User, UpdateProfileArgs>(
///     mutationKey: 'user:update',
///     mutationFn: (args) => api.updateProfile(args),
///   );
/// }
/// ```
extension ZenControllerQueryExtension on ZenController {
  /// Create a [ZenQuery] explicitly tracked and auto-disposed by this controller.
  ZenQuery<T> query<T>({
    required Object queryKey,
    required ZenQueryFetcher<T> fetcher,
    ZenQueryConfig? config,
    T? initialData,
    ZenScope? scope,
    bool autoDispose = true,
    bool registerInCache = true,
    bool enabled = true,
    List<String>? tags,
  }) {
    if (isDisposed) {
      throw StateError('Cannot create query on disposed controller');
    }
    return trackController(
      ZenQuery<T>(
        queryKey: queryKey,
        fetcher: fetcher,
        config: config,
        initialData: initialData,
        scope: scope,
        autoDispose: autoDispose,
        registerInCache: registerInCache,
        enabled: enabled,
        tags: tags,
      ),
    );
  }

  /// Create a [ZenInfiniteQuery] explicitly tracked and auto-disposed by this controller.
  ZenInfiniteQuery<T> infiniteQuery<T>({
    required Object queryKey,
    required Future<T> Function(dynamic pageParam, ZenCancelToken cancelToken)
        infiniteFetcher,
    required dynamic Function(T lastPage, List<T> allPages) getNextPageParam,
    dynamic Function(T firstPage, List<T> allPages)? getPreviousPageParam,
    dynamic initialPageParam,
    int? maxPages,
    ZenQueryConfig? config,
    List<T>? initialData,
    ZenScope? scope,
    bool autoDispose = true,
    bool enabled = true,
    List<String>? tags,
  }) {
    if (isDisposed) {
      throw StateError('Cannot create infinite query on disposed controller');
    }
    return trackController(
      ZenInfiniteQuery<T>(
        queryKey: queryKey,
        infiniteFetcher: infiniteFetcher,
        getNextPageParam: getNextPageParam,
        getPreviousPageParam: getPreviousPageParam,
        initialPageParam: initialPageParam,
        maxPages: maxPages,
        config: config,
        initialData: initialData,
        scope: scope,
        autoDispose: autoDispose,
        enabled: enabled,
        tags: tags,
      ),
    );
  }

  /// Create a [ZenStreamQuery] explicitly tracked and auto-disposed by this controller.
  ZenStreamQuery<T> streamQuery<T>({
    required Object queryKey,
    required Stream<T> Function() streamFn,
    ZenQueryConfig? config,
    T? initialData,
    ZenScope? scope,
    bool autoDispose = true,
    bool autoSubscribe = true,
    List<String>? tags,
  }) {
    if (isDisposed) {
      throw StateError('Cannot create stream query on disposed controller');
    }
    return trackController(
      ZenStreamQuery<T>(
        queryKey: queryKey,
        streamFn: streamFn,
        config: config,
        initialData: initialData,
        scope: scope,
        autoDispose: autoDispose,
        autoSubscribe: autoSubscribe,
        tags: tags,
      ),
    );
  }

  /// Create a [ZenMutation] explicitly tracked and auto-disposed by this controller.
  ZenMutation<TData, TVariables> mutation<TData, TVariables>({
    required Future<TData> Function(TVariables variables) mutationFn,
    String? mutationKey,
    FutureOr<Object?> Function(TVariables variables)? onMutate,
    void Function(TData data, TVariables variables, Object? context)? onSuccess,
    void Function(Object error, TVariables variables, Object? context)? onError,
    void Function(
      TData? data,
      Object? error,
      TVariables variables,
      Object? context,
    )? onSettled,
    int retryCount = 0,
    Duration retryDelay = const Duration(milliseconds: 200),
    RetryDelayFn? retryDelayFn,
    Duration maxRetryDelay = const Duration(seconds: 30),
    double retryBackoffMultiplier = 2.0,
    bool exponentialBackoff = true,
    bool retryWithJitter = true,
  }) {
    if (isDisposed) {
      throw StateError('Cannot create mutation on disposed controller');
    }
    return trackController(
      ZenMutation<TData, TVariables>(
        mutationFn: mutationFn,
        mutationKey: mutationKey,
        onMutate: onMutate,
        onSuccess: onSuccess,
        onError: onError,
        onSettled: onSettled,
        retryCount: retryCount,
        retryDelay: retryDelay,
        retryDelayFn: retryDelayFn,
        maxRetryDelay: maxRetryDelay,
        retryBackoffMultiplier: retryBackoffMultiplier,
        exponentialBackoff: exponentialBackoff,
        retryWithJitter: retryWithJitter,
      ),
    );
  }
}
