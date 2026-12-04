import 'dart:async';
import '../../controllers/zen_controller.dart';
import '../../core/zen_container.dart';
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
/// `late final` field read for the first time during `build()`, and automatically
/// binds to the controller's owning [ZenContainer].
extension ZenControllerQueryExtension on ZenController {
  /// Create a [ZenQuery] explicitly tracked and auto-disposed by this controller.
  ZenQuery<T> query<T>({
    required Object queryKey,
    required ZenQueryFetcher<T> fetcher,
    ZenQueryConfig? config,
    T? initialData,
    ZenScope? scope,
    ZenContainer? container,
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
        container: container ?? scope?.container ?? this.container,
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
    ZenContainer? container,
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
        container: container ?? scope?.container ?? this.container,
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
    ZenContainer? container,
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
        container: container ?? scope?.container ?? this.container,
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
    ZenContainer? container,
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
        container: container ?? this.container,
      ),
    );
  }

  /// Create an auto-tracked, container-bound optimistic list-append/prepend mutation.
  ZenMutation<TData, TData> listPutMutation<TData>({
    required Object queryKey,
    String? mutationKey,
    required Future<TData> Function(TData item) mutationFn,
    bool addToStart = true,
    void Function(TData data, TData item, Object? context)? onSuccess,
    void Function(Object error, TData item)? onError,
    ZenContainer? container,
  }) {
    if (isDisposed) {
      throw StateError('Cannot create mutation on disposed controller');
    }
    return trackController(
      ZenMutation.listPut<TData>(
        queryKey: queryKey,
        mutationKey: mutationKey,
        mutationFn: mutationFn,
        addToStart: addToStart,
        onSuccess: onSuccess,
        onError: onError,
        container: container ?? this.container,
      ),
    );
  }

  /// Create an auto-tracked, container-bound optimistic list-update mutation.
  ZenMutation<TData, TData> listSetMutation<TData>({
    required Object queryKey,
    String? mutationKey,
    required Future<TData> Function(TData item) mutationFn,
    required bool Function(TData item, TData updated) where,
    void Function(TData data, TData item, Object? context)? onSuccess,
    void Function(Object error, TData item)? onError,
    ZenContainer? container,
  }) {
    if (isDisposed) {
      throw StateError('Cannot create mutation on disposed controller');
    }
    return trackController(
      ZenMutation.listSet<TData>(
        queryKey: queryKey,
        mutationKey: mutationKey,
        mutationFn: mutationFn,
        where: where,
        onSuccess: onSuccess,
        onError: onError,
        container: container ?? this.container,
      ),
    );
  }

  /// Create an auto-tracked, container-bound optimistic list-remove mutation.
  ZenMutation<void, TData> listRemoveMutation<TData>({
    required Object queryKey,
    String? mutationKey,
    required Future<void> Function(TData item) mutationFn,
    required bool Function(TData item, TData toRemove) where,
    void Function(TData item, Object? context)? onSuccess,
    void Function(Object error, TData item)? onError,
    ZenContainer? container,
  }) {
    if (isDisposed) {
      throw StateError('Cannot create mutation on disposed controller');
    }
    return trackController(
      ZenMutation.listRemove<TData>(
        queryKey: queryKey,
        mutationKey: mutationKey,
        mutationFn: mutationFn,
        where: where,
        onSuccess: onSuccess,
        onError: onError,
        container: container ?? this.container,
      ),
    );
  }

  /// Create an auto-tracked, container-bound optimistic single-value create mutation.
  ZenMutation<TData, TData> putMutation<TData>({
    required Object queryKey,
    String? mutationKey,
    required Future<TData> Function(TData value) mutationFn,
    void Function(TData data, TData value, Object? context)? onSuccess,
    void Function(Object error, TData value)? onError,
    ZenContainer? container,
  }) {
    if (isDisposed) {
      throw StateError('Cannot create mutation on disposed controller');
    }
    return trackController(
      ZenMutation.put<TData>(
        queryKey: queryKey,
        mutationKey: mutationKey,
        mutationFn: mutationFn,
        onSuccess: onSuccess,
        onError: onError,
        container: container ?? this.container,
      ),
    );
  }

  /// Create an auto-tracked, container-bound optimistic single-value update mutation.
  ZenMutation<TData, TData> setMutation<TData>({
    required Object queryKey,
    String? mutationKey,
    required Future<TData> Function(TData value) mutationFn,
    void Function(TData data, TData value, Object? context)? onSuccess,
    void Function(Object error, TData value)? onError,
    ZenContainer? container,
  }) {
    if (isDisposed) {
      throw StateError('Cannot create mutation on disposed controller');
    }
    return trackController(
      ZenMutation.set<TData>(
        queryKey: queryKey,
        mutationKey: mutationKey,
        mutationFn: mutationFn,
        onSuccess: onSuccess,
        onError: onError,
        container: container ?? this.container,
      ),
    );
  }

  /// Create an auto-tracked, container-bound optimistic single-value remove mutation.
  ZenMutation<void, void> removeMutation({
    required Object queryKey,
    String? mutationKey,
    required Future<void> Function() mutationFn,
    void Function(Object? context)? onSuccess,
    void Function(Object error)? onError,
    ZenContainer? container,
  }) {
    if (isDisposed) {
      throw StateError('Cannot create mutation on disposed controller');
    }
    return trackController(
      ZenMutation.remove(
        queryKey: queryKey,
        mutationKey: mutationKey,
        mutationFn: mutationFn,
        onSuccess: onSuccess,
        onError: onError,
        container: container ?? this.container,
      ),
    );
  }
}
