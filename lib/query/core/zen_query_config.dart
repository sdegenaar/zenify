import 'package:flutter/foundation.dart';

import 'package:zenify/query/core/zen_storage.dart';
import 'package:zenify/query/core/zen_query_enums.dart';

/// Configuration for ZenQuery.
///
/// Supports true partial overrides when merged with [ZenQueryClient] defaults:
/// only fields explicitly passed to the constructor override the base config,
/// while all public getters remain non-nullable and fall back to library defaults.
@immutable
class ZenQueryConfig<T> {
  static const Duration defaultStaleTime = Duration(seconds: 30);
  static const Duration defaultCacheTime = Duration(minutes: 5);
  static const RefetchBehavior defaultRefetchOnMount = RefetchBehavior.ifStale;
  static const RefetchBehavior defaultRefetchOnFocus = RefetchBehavior.never;
  static const RefetchBehavior defaultRefetchOnReconnect =
      RefetchBehavior.ifStale;
  static const NetworkMode defaultNetworkMode = NetworkMode.online;
  static const bool defaultEnableBackgroundRefetch = false;
  static const int defaultRetryCount = 3;
  static const Duration defaultRetryDelay = Duration(milliseconds: 200);
  static const Duration defaultMaxRetryDelay = Duration(seconds: 30);
  static const double defaultRetryBackoffMultiplier = 2.0;
  static const bool defaultExponentialBackoff = true;
  static const bool defaultRetryWithJitter = true;
  static const bool defaultRetryWhenOnline = false;
  static const bool defaultAutoPauseOnBackground = false;
  static const bool defaultRefetchOnResume = false;
  static const bool defaultPersist = false;

  final Duration? _staleTime;
  final Duration? _cacheTime;
  final RefetchBehavior? _refetchOnMount;
  final RefetchBehavior? _refetchOnFocus;
  final RefetchBehavior? _refetchOnReconnect;
  final NetworkMode? _networkMode;
  final bool? _enableBackgroundRefetch;
  final int? _retryCount;
  final Duration? _retryDelay;
  final Duration? _maxRetryDelay;
  final double? _retryBackoffMultiplier;
  final bool? _exponentialBackoff;
  final bool? _retryWithJitter;
  final bool? _retryWhenOnline;
  final bool? _autoPauseOnBackground;
  final bool? _refetchOnResume;
  final bool? _persist;

  /// How long data remains fresh before being considered stale (default: 30 seconds).
  Duration get staleTime => _staleTime ?? defaultStaleTime;

  /// How long inactive cache data remains in memory before garbage collection (default: 5 minutes).
  Duration get cacheTime => _cacheTime ?? defaultCacheTime;

  /// Whether to refetch when component mounts (default: [RefetchBehavior.ifStale]).
  RefetchBehavior get refetchOnMount =>
      _refetchOnMount ?? defaultRefetchOnMount;

  /// Whether to refetch when window gains focus (default: [RefetchBehavior.never]).
  RefetchBehavior get refetchOnFocus =>
      _refetchOnFocus ?? defaultRefetchOnFocus;

  /// Whether to refetch when network reconnects (default: [RefetchBehavior.ifStale]).
  RefetchBehavior get refetchOnReconnect =>
      _refetchOnReconnect ?? defaultRefetchOnReconnect;

  /// Network usage mode (default: [NetworkMode.online]).
  NetworkMode get networkMode => _networkMode ?? defaultNetworkMode;

  /// Interval for background refetching (`null` = disabled).
  final Duration? refetchInterval;

  /// Whether to enable background refetching (default: `false`).
  bool get enableBackgroundRefetch =>
      _enableBackgroundRefetch ?? defaultEnableBackgroundRefetch;

  /// Number of retry attempts (default: `3`).
  int get retryCount => _retryCount ?? defaultRetryCount;

  /// Base delay between retries when [retryDelayFn] is null (default: 200ms).
  Duration get retryDelay => _retryDelay ?? defaultRetryDelay;

  /// Custom function to calculate retry delay based on attempt and error.
  final RetryDelayFn? retryDelayFn;

  /// Maximum delay for retries (default: 30 seconds).
  Duration get maxRetryDelay => _maxRetryDelay ?? defaultMaxRetryDelay;

  /// Multiplier for exponential backoff (default: `2.0`).
  double get retryBackoffMultiplier =>
      _retryBackoffMultiplier ?? defaultRetryBackoffMultiplier;

  /// Whether to use exponential backoff for retries (default: `true`).
  bool get exponentialBackoff =>
      _exponentialBackoff ?? defaultExponentialBackoff;

  /// Whether to add random jitter to retry delays (default: `true`).
  bool get retryWithJitter => _retryWithJitter ?? defaultRetryWithJitter;

  /// Whether to pause retrying when offline and resume automatically on reconnect (default: `false`).
  bool get retryWhenOnline => _retryWhenOnline ?? defaultRetryWhenOnline;

  /// Whether to automatically pause queries when app goes to background (default: `false`).
  bool get autoPauseOnBackground =>
      _autoPauseOnBackground ?? defaultAutoPauseOnBackground;

  /// Whether to refetch stale data when resuming from background (default: `false`).
  bool get refetchOnResume => _refetchOnResume ?? defaultRefetchOnResume;

  /// Whether to persist this query's data (default: `false`).
  bool get persist => _persist ?? defaultPersist;

  /// Function to deserialize a `Map<String, dynamic>` into data (for hydration).
  final T Function(Map<String, dynamic> json)? fromJson;

  /// Function to serialize data into a `Map<String, dynamic>` (for persistence).
  final Map<String, dynamic> Function(T data)? toJson;

  /// Custom storage implementation (defaults to global storage if null).
  final ZenStorage? storage;

  /// Placeholder data to show while the query is loading.
  /// This does not persist to cache.
  final T? placeholderData;

  const ZenQueryConfig({
    Duration? staleTime,
    Duration? cacheTime,
    RefetchBehavior? refetchOnMount,
    RefetchBehavior? refetchOnFocus,
    RefetchBehavior? refetchOnReconnect,
    NetworkMode? networkMode,
    this.refetchInterval,
    bool? enableBackgroundRefetch,
    int? retryCount,
    Duration? retryDelay,
    this.retryDelayFn,
    Duration? maxRetryDelay,
    double? retryBackoffMultiplier,
    bool? exponentialBackoff,
    bool? retryWithJitter,
    bool? retryWhenOnline,
    bool? autoPauseOnBackground,
    bool? refetchOnResume,
    bool? persist,
    this.fromJson,
    this.toJson,
    this.storage,
    this.placeholderData,
  })  : _staleTime = staleTime,
        _cacheTime = cacheTime,
        _refetchOnMount = refetchOnMount,
        _refetchOnFocus = refetchOnFocus,
        _refetchOnReconnect = refetchOnReconnect,
        _networkMode = networkMode,
        _enableBackgroundRefetch = enableBackgroundRefetch,
        _retryCount = retryCount,
        _retryDelay = retryDelay,
        _maxRetryDelay = maxRetryDelay,
        _retryBackoffMultiplier = retryBackoffMultiplier,
        _exponentialBackoff = exponentialBackoff,
        _retryWithJitter = retryWithJitter,
        _retryWhenOnline = retryWhenOnline,
        _autoPauseOnBackground = autoPauseOnBackground,
        _refetchOnResume = refetchOnResume,
        _persist = persist;

  /// Standard library defaults
  static const defaults = ZenQueryConfig();

  /// Merge with another config (explicit fields on [other] take precedence,
  /// while omitted fields on [other] preserve this config's values).
  ZenQueryConfig<T> merge(ZenQueryConfig<T>? other) {
    if (other == null) return this;

    return ZenQueryConfig<T>(
      staleTime: other._staleTime ?? _staleTime,
      cacheTime: other._cacheTime ?? _cacheTime,
      refetchOnMount: other._refetchOnMount ?? _refetchOnMount,
      refetchOnFocus: other._refetchOnFocus ?? _refetchOnFocus,
      refetchOnReconnect: other._refetchOnReconnect ?? _refetchOnReconnect,
      networkMode: other._networkMode ?? _networkMode,
      refetchInterval: other.refetchInterval ?? refetchInterval,
      enableBackgroundRefetch:
          other._enableBackgroundRefetch ?? _enableBackgroundRefetch,
      retryCount: other._retryCount ?? _retryCount,
      retryDelay: other._retryDelay ?? _retryDelay,
      retryDelayFn: other.retryDelayFn ?? retryDelayFn,
      maxRetryDelay: other._maxRetryDelay ?? _maxRetryDelay,
      retryBackoffMultiplier:
          other._retryBackoffMultiplier ?? _retryBackoffMultiplier,
      exponentialBackoff: other._exponentialBackoff ?? _exponentialBackoff,
      retryWithJitter: other._retryWithJitter ?? _retryWithJitter,
      retryWhenOnline: other._retryWhenOnline ?? _retryWhenOnline,
      autoPauseOnBackground:
          other._autoPauseOnBackground ?? _autoPauseOnBackground,
      refetchOnResume: other._refetchOnResume ?? _refetchOnResume,
      persist: other._persist ?? _persist,
      fromJson: other.fromJson ?? fromJson,
      toJson: other.toJson ?? toJson,
      storage: other.storage ?? storage,
      placeholderData: other.placeholderData ?? placeholderData,
    );
  }

  /// Create a copy with specific fields overridden while keeping unset fields
  /// unset so subsequent [merge] calls still preserve partial semantics.
  ZenQueryConfig<T> copyWith({
    Duration? staleTime,
    Duration? cacheTime,
    RefetchBehavior? refetchOnMount,
    RefetchBehavior? refetchOnFocus,
    RefetchBehavior? refetchOnReconnect,
    NetworkMode? networkMode,
    Duration? refetchInterval,
    bool? enableBackgroundRefetch,
    int? retryCount,
    Duration? retryDelay,
    RetryDelayFn? retryDelayFn,
    Duration? maxRetryDelay,
    double? retryBackoffMultiplier,
    bool? exponentialBackoff,
    bool? retryWithJitter,
    bool? retryWhenOnline,
    bool? autoPauseOnBackground,
    bool? refetchOnResume,
    bool? persist,
    T Function(Map<String, dynamic> json)? fromJson,
    Map<String, dynamic> Function(T data)? toJson,
    ZenStorage? storage,
    T? placeholderData,
  }) {
    return ZenQueryConfig<T>(
      staleTime: staleTime ?? _staleTime,
      cacheTime: cacheTime ?? _cacheTime,
      refetchOnMount: refetchOnMount ?? _refetchOnMount,
      refetchOnFocus: refetchOnFocus ?? _refetchOnFocus,
      refetchOnReconnect: refetchOnReconnect ?? _refetchOnReconnect,
      networkMode: networkMode ?? _networkMode,
      refetchInterval: refetchInterval ?? this.refetchInterval,
      enableBackgroundRefetch:
          enableBackgroundRefetch ?? _enableBackgroundRefetch,
      retryCount: retryCount ?? _retryCount,
      retryDelay: retryDelay ?? _retryDelay,
      retryDelayFn: retryDelayFn ?? this.retryDelayFn,
      maxRetryDelay: maxRetryDelay ?? _maxRetryDelay,
      retryBackoffMultiplier: retryBackoffMultiplier ?? _retryBackoffMultiplier,
      exponentialBackoff: exponentialBackoff ?? _exponentialBackoff,
      retryWithJitter: retryWithJitter ?? _retryWithJitter,
      retryWhenOnline: retryWhenOnline ?? _retryWhenOnline,
      autoPauseOnBackground: autoPauseOnBackground ?? _autoPauseOnBackground,
      refetchOnResume: refetchOnResume ?? _refetchOnResume,
      persist: persist ?? _persist,
      fromJson: fromJson ?? this.fromJson,
      toJson: toJson ?? this.toJson,
      storage: storage ?? this.storage,
      placeholderData: placeholderData ?? this.placeholderData,
    );
  }

  /// Cast configuration to a new type, preserving partial-override fields.
  ZenQueryConfig<R> cast<R>() {
    if (this is ZenQueryConfig<R>) {
      return this as ZenQueryConfig<R>;
    }
    return ZenQueryConfig<R>(
      staleTime: _staleTime,
      cacheTime: _cacheTime,
      refetchOnMount: _refetchOnMount,
      refetchOnFocus: _refetchOnFocus,
      refetchOnReconnect: _refetchOnReconnect,
      networkMode: _networkMode,
      refetchInterval: refetchInterval,
      enableBackgroundRefetch: _enableBackgroundRefetch,
      retryCount: _retryCount,
      retryDelay: _retryDelay,
      retryDelayFn: retryDelayFn,
      maxRetryDelay: _maxRetryDelay,
      retryBackoffMultiplier: _retryBackoffMultiplier,
      exponentialBackoff: _exponentialBackoff,
      retryWithJitter: _retryWithJitter,
      retryWhenOnline: _retryWhenOnline,
      autoPauseOnBackground: _autoPauseOnBackground,
      refetchOnResume: _refetchOnResume,
      persist: _persist,
      fromJson: fromJson != null ? (json) => fromJson!(json) as R : null,
      toJson: toJson != null ? (data) => toJson!(data as T) : null,
      storage: storage,
      placeholderData: placeholderData as R?,
    );
  }
}
