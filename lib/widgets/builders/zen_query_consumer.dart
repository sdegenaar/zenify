// lib/widgets/builders/zen_query_consumer.dart
//
// ZenQueryConsumer — declarative query fetch + build in a single widget.
//
// Designed for read-only, stateless data display where creating a dedicated
// controller is unnecessary boilerplate. For mutations, pagination, or shared
// state across multiple widgets, use ZenQueryBuilder with a ZenController.

import 'package:flutter/widgets.dart';
import '../../core/zen_container.dart';
import '../../query/core/query_key.dart';
import '../../query/logic/zen_query.dart';
import '../../query/core/zen_query_config.dart';
import '../scope/zen_root_scope.dart';
import 'zen_query_builder.dart';

/// A self-contained widget that creates, fetches, and renders a [ZenQuery]
/// without requiring a separate controller or module.
///
/// Automatically resolves its owning [ZenContainer] from the nearest
/// [ZenRootScope] ancestor (falling back to [ZenContainer.global] when no
/// [ZenRootScope] is present).
class ZenQueryConsumer<T> extends StatefulWidget {
  /// Unique key for caching and deduplication. Matches the same key in other
  /// [ZenQueryConsumer] or [ZenQueryBuilder] widgets to share cached data.
  final Object queryKey;

  /// The async function that fetches data.
  final ZenQueryFetcher<T> fetcher;

  /// Builder for the success state. Required.
  final Widget Function(T data) data;

  /// Builder for the loading state.
  /// Defaults to a centered `ZenLoadingIndicator`.
  final Widget Function()? loading;

  /// Builder for the error state with a retry callback.
  /// Defaults to the built-in [ZenQueryBuilder] error UI.
  final Widget Function(Object error, VoidCallback retry)? error;

  /// Builder for the idle state (before the first fetch).
  /// Defaults to [SizedBox.shrink].
  final Widget Function()? idle;

  /// Query configuration — stale time, caching, retry policy etc.
  final ZenQueryConfig<T>? config;

  /// Initial data shown before the first fetch completes.
  final T? initialData;

  /// Whether to automatically fetch when the widget mounts. Defaults to true.
  final bool autoFetch;

  /// Whether to show stale data while a background refetch is in progress.
  /// Defaults to true.
  final bool showStaleData;

  /// If true, keeps showing the data from the previous query instance
  /// (if available) while the new query is loading.
  final bool keepPreviousData;

  /// Optional query tags for group-based invalidation/refetching.
  final List<String>? tags;

  /// Optional explicit [ZenContainer] override (defaults to nearest
  /// [ZenRootScope] container or [ZenContainer.global]).
  final ZenContainer? container;

  /// Clears refcount and ownership tracking tables on [ZenContainer.global].
  /// Called automatically by `Zen.reset()`.
  static void resetTracking() {
    ZenContainer.global.resetConsumerTracking();
  }

  const ZenQueryConsumer({
    super.key,
    required this.queryKey,
    required this.fetcher,
    required this.data,
    this.loading,
    this.error,
    this.idle,
    this.config,
    this.initialData,
    this.autoFetch = true,
    this.showStaleData = true,
    this.keepPreviousData = false,
    this.tags,
    this.container,
  });

  @override
  State<ZenQueryConsumer<T>> createState() => _ZenQueryConsumerState<T>();
}

class _ZenQueryConsumerState<T> extends State<ZenQueryConsumer<T>> {
  ZenContainer? _container;
  late ZenQuery<T> _query;
  late String _normalizedKey;
  bool _initialized = false;

  ZenContainer _resolveContainer() =>
      widget.container ?? ZenRootScope.maybeOf(context) ?? ZenContainer.global;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final resolved = _resolveContainer();

    if (!_initialized) {
      _container = resolved;
      _normalizedKey = QueryKey.normalize(widget.queryKey);
      _query = _acquireQuery(resolved);
      _initialized = true;
    } else if (!identical(resolved, _container)) {
      final oldContainer = _container!;
      final oldKey = _normalizedKey;
      final oldQuery = _query;
      _container = resolved;
      _query = _acquireQuery(resolved);
      _releaseQuery(oldContainer, oldKey, oldQuery);
    }
  }

  @override
  void didUpdateWidget(ZenQueryConsumer<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newKey = QueryKey.normalize(widget.queryKey);
    final newContainer = _resolveContainer();
    final containerChanged = !identical(newContainer, _container);

    if (newKey != _normalizedKey || containerChanged) {
      final oldContainer = _container!;
      final oldKey = _normalizedKey;
      final oldQuery = _query;
      _container = newContainer;
      _normalizedKey = newKey;
      _query = _acquireQuery(newContainer);
      _releaseQuery(oldContainer, oldKey, oldQuery);
    }
  }

  void _releaseQuery(
    ZenContainer oldContainer,
    String oldKey,
    ZenQuery<T> oldQuery,
  ) {
    if (widget.keepPreviousData) {
      // Defer release until after this frame so child ZenQueryBuilder.didUpdateWidget
      // can safely snapshot oldQuery.data.value before disposal.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        oldContainer.releaseConsumerQuery(oldKey, oldQuery);
      });
    } else {
      oldContainer.releaseConsumerQuery(oldKey, oldQuery);
    }
  }

  ZenQuery<T> _acquireQuery(ZenContainer container) {
    return container.acquireConsumerQuery<T>(
      queryKey: widget.queryKey,
      normalizedKey: _normalizedKey,
      fetcher: widget.fetcher,
      config: widget.config,
      initialData: widget.initialData,
      tags: widget.tags,
    );
  }

  @override
  void dispose() {
    if (_initialized && _container != null) {
      _container!.releaseConsumerQuery(_normalizedKey, _query);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ZenQueryBuilder<T>(
      query: _query,
      builder: (context, value) => widget.data(value),
      loading: widget.loading,
      error: widget.error,
      idle: widget.idle,
      autoFetch: widget.autoFetch,
      showStaleData: widget.showStaleData,
      keepPreviousData: widget.keepPreviousData,
    );
  }
}
