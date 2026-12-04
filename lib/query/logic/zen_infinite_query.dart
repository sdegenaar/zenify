import 'dart:async';
import 'package:zenify/query/core/zen_cancel_token.dart';
import '../../core/zen_logger.dart';
import '../../reactive/core/rx_value.dart';
import 'zen_query.dart';
import '../core/zen_query_enums.dart';

/// A specialized query for infinite scrolling / pagination.
///
/// It manages a list of pages [List<T>] and handles fetching the next page
/// based on the previous page's data.
///
/// [T] is the type of data in a single page (e.g. a Page object or a List of items).
class ZenInfiniteQuery<T> extends ZenQuery<List<T>> {
  /// Function to determine the next page param based on the last page.
  /// Return null if there are no more pages.
  final dynamic Function(T lastPage, List<T> allPages) getNextPageParam;

  /// Function to determine the previous page param based on the first page.
  /// Return null if there are no previous pages.
  final dynamic Function(T firstPage, List<T> allPages)? getPreviousPageParam;

  /// The actual fetcher that takes a page param and a cancel token.
  final Future<T> Function(dynamic pageParam, ZenCancelToken cancelToken)
      infiniteFetcher;

  /// The initial page parameter to use for the first page.
  final dynamic initialPageParam;

  /// Maximum number of pages to keep in memory at any one time.
  ///
  /// - `null` (default) — keep all pages, no limit.
  /// - `N > 0` — when a new page is fetched and the total exceeds N, the oldest
  ///   page is evicted. For [fetchNextPage] the first (oldest) page is dropped;
  ///   for [fetchPreviousPage] the last page is dropped.
  final int? maxPages;

  // Tracks if we are currently fetching the next page
  final RxBool isFetchingNextPage = RxBool(false);

  // Tracks if we are currently fetching the previous page
  final RxBool isFetchingPreviousPage = RxBool(false);

  // Tracks if there is a next page available
  final RxBool hasNextPage = RxBool(true);

  // Tracks if there is a previous page available
  final RxBool hasPreviousPage = RxBool(false);

  // Stores the next page param to be used
  dynamic _nextPageParam;

  // Stores the previous page param to be used
  dynamic _previousPageParam;

  /// Token for the current "next page" fetch to allow specific cancellation
  ZenCancelToken? _nextPageCancelToken;

  /// Token for the current "previous page" fetch
  ZenCancelToken? _previousPageCancelToken;

  /// Active retry timers for page fetches (cancelled on cancel/dispose/refresh)
  Timer? _nextPageRetryTimer;
  Completer<void>? _nextPageRetryCompleter;
  Timer? _previousPageRetryTimer;
  Completer<void>? _previousPageRetryCompleter;

  ZenInfiniteQuery({
    required super.queryKey,
    required this.infiniteFetcher,
    required this.getNextPageParam,
    this.getPreviousPageParam,
    this.initialPageParam,
    this.maxPages,
    super.config,
    List<T>? initialData,
    super.scope,
    super.container,
    super.autoDispose,
    super.enabled,
    super.tags,
  })  : assert(maxPages == null || maxPages > 0,
            'maxPages must be null (unlimited) or a positive integer. Use null to keep all pages.'),
        _nextPageParam = initialPageParam,
        _previousPageParam =
            initialPageParam, // Initially same, logic corrects it
        super(
          initialData: (initialData != null &&
                  maxPages != null &&
                  maxPages > 0 &&
                  initialData.length > maxPages)
              ? initialData.sublist(initialData.length - maxPages)
              : initialData,
          fetcher: (token) async {
            final firstPage = await infiniteFetcher(initialPageParam, token);
            return [firstPage];
          },
        ) {
    // Listen to data changes to recalculate cursors (e.g. after hydration)
    // This supports offline persistence where data is restored but params are lost.
    data.addListener(() {
      final pages = data.value;
      if (pages != null && pages.isNotEmpty) {
        _updateParams(pages);
      }
    });
  }

  /// Fetch the next page of data.
  ///
  /// Respects `config.networkMode`, `config.retryCount`, backoff delays, and
  /// `fetchStatus`. If already fetching or no next page exists, does nothing.
  Future<void> fetchNextPage() => _fetchPage(isNext: true);

  /// Fetch the previous page of data.
  ///
  /// Respects `config.networkMode`, `config.retryCount`, backoff delays, and
  /// `fetchStatus`. If already fetching or no previous page exists, does nothing.
  Future<void> fetchPreviousPage() => _fetchPage(isNext: false);

  Future<void> _fetchPage({required bool isNext}) async {
    final flag = isNext ? isFetchingNextPage : isFetchingPreviousPage;
    final hasMore = isNext ? hasNextPage : hasPreviousPage;
    if (flag.value || !hasMore.value || isDisposed) {
      return;
    }

    // Respect networkMode when offline
    if (!container.queryCache.isOnline &&
        config.networkMode != NetworkMode.always) {
      fetchStatus.value = ZenQueryFetchStatus.paused;
      update();
      return;
    }

    flag.value = true;
    fetchStatus.value = ZenQueryFetchStatus.fetching;
    update();

    final param = isNext ? _nextPageParam : _previousPageParam;
    final label = isNext ? 'next' : 'previous';
    _cancelPageRequest(isNext: isNext, reason: 'New $label page fetch started');
    final token = ZenCancelToken('Fetching $label page');
    if (isNext) {
      _nextPageCancelToken = token;
    } else {
      _previousPageCancelToken = token;
    }

    container.activeFetches.value++;
    var pausedOffline = false;
    try {
      int retryAttempt = 0;
      late T newPage;

      while (true) {
        try {
          newPage = await infiniteFetcher(param, token);
          break;
        } catch (e) {
          if (isDisposed || token.isCancelled) return;

          if (!container.queryCache.isOnline &&
              config.networkMode != NetworkMode.always) {
            pausedOffline = true;
            fetchStatus.value = ZenQueryFetchStatus.paused;
            return;
          }

          if (retryAttempt >= config.retryCount) {
            rethrow;
          }

          retryAttempt++;
          ZenLogger.logDebug(
              'Infinite query $queryKey ($label page) failed, retrying ($retryAttempt/${config.retryCount})');
          final delay = calculateRetryDelay(retryAttempt, e);
          await _pageCancellableDelay(isNext: isNext, delay: delay);
          if (isDisposed || token.isCancelled) return;
        }
      }

      if (isDisposed || token.isCancelled) return;

      final currentPages = data.value ?? [];
      var allPages =
          isNext ? [...currentPages, newPage] : [newPage, ...currentPages];

      if (maxPages != null && maxPages! > 0 && allPages.length > maxPages!) {
        allPages = isNext
            ? allPages.sublist(allPages.length - maxPages!)
            : allPages.sublist(0, maxPages!);
      }

      _updateDataAndCache(allPages);
      _updateParams(allPages);

      if (status.value != ZenQueryStatus.success) {
        status.value = ZenQueryStatus.success; // coverage:ignore-line
      }

      error.value = null;
    } catch (e, s) {
      _handleFetchError(e, s, token);
    } finally {
      if (!container.isDisposed) {
        container.activeFetches.value--;
      }
      if (!isDisposed) {
        flag.value = false;
        if (isNext && _nextPageCancelToken == token) {
          _nextPageCancelToken = null;
        } else if (!isNext && _previousPageCancelToken == token) {
          _previousPageCancelToken = null;
        }
        if (!pausedOffline &&
            !isFetchingNextPage.value &&
            !isFetchingPreviousPage.value) {
          fetchStatus.value = ZenQueryFetchStatus.idle;
        }
        update();
      }
    }
  }

  Future<void> _pageCancellableDelay({
    required bool isNext,
    required Duration delay,
  }) {
    _cancelPageRetryTimer(isNext: isNext);
    final completer = Completer<void>();
    final timer = Timer(delay, () {
      if (isNext) {
        _nextPageRetryTimer = null;
      } else {
        _previousPageRetryTimer = null;
      }
      if (!completer.isCompleted) {
        completer.complete();
      }
    });
    if (isNext) {
      _nextPageRetryCompleter = completer;
      _nextPageRetryTimer = timer;
    } else {
      _previousPageRetryCompleter = completer;
      _previousPageRetryTimer = timer;
    }
    return completer.future;
  }

  void _cancelPageRetryTimer({required bool isNext}) {
    if (isNext) {
      _nextPageRetryTimer?.cancel();
      _nextPageRetryTimer = null;
      if (_nextPageRetryCompleter != null &&
          !_nextPageRetryCompleter!.isCompleted) {
        _nextPageRetryCompleter!.complete();
      }
      _nextPageRetryCompleter = null;
    } else {
      _previousPageRetryTimer?.cancel();
      _previousPageRetryTimer = null;
      if (_previousPageRetryCompleter != null &&
          !_previousPageRetryCompleter!.isCompleted) {
        _previousPageRetryCompleter!.complete();
      }
      _previousPageRetryCompleter = null;
    }
  }

  void _cancelPageRequest({required bool isNext, required String reason}) {
    _cancelPageRetryTimer(isNext: isNext);
    if (isNext) {
      _nextPageCancelToken?.cancel(reason);
      _nextPageCancelToken = null;
    } else {
      _previousPageCancelToken?.cancel(reason);
      _previousPageCancelToken = null;
    }
  }

  void _updateDataAndCache(List<T> allPages) {
    data.value = allPages;
    container.queryCache.updateCache(cacheKey, allPages, DateTime.now());
  }

  void _handleFetchError(Object e, StackTrace s, ZenCancelToken token) {
    if (!isDisposed && !token.isCancelled) {
      error.value = e;
      container.notifyQueryError(this, e, s);
    }
  }

  @override
  Future<List<T>> fetch({bool force = false}) async {
    // Cancel in-flight pagination fetches on full refresh, but defer cursor reset
    // until super.fetch succeeds so a failed refresh preserves existing pagination state.
    if (force) {
      _cancelPageRequest(isNext: true, reason: 'Full refresh triggered');
      _cancelPageRequest(isNext: false, reason: 'Full refresh triggered');
      isFetchingNextPage.value = false;
      isFetchingPreviousPage.value = false;
    }

    final result = await super.fetch(force: force);

    if (!isDisposed && result.isNotEmpty) {
      _updateParams(result);
    }

    return result;
  }

  void _updateParams(List<T> pages) {
    if (pages.isEmpty) return;

    final nextParam = getNextPageParam(pages.last, pages);
    _nextPageParam = nextParam;
    hasNextPage.value = nextParam != null;

    if (getPreviousPageParam != null) {
      final prevParam = getPreviousPageParam!(pages.first, pages);
      _previousPageParam = prevParam;
      hasPreviousPage.value = prevParam != null;
    }
  }

  @override
  void cancel([String reason = 'Query cancelled']) {
    _cancelPageRequest(isNext: true, reason: reason);
    _cancelPageRequest(isNext: false, reason: reason);
    if (!isDisposed) {
      isFetchingNextPage.value = false;
      isFetchingPreviousPage.value = false;
    }
    super.cancel(reason);
  }

  @override
  void reset() {
    _cancelPageRequest(isNext: true, reason: 'Query reset');
    _cancelPageRequest(isNext: false, reason: 'Query reset');
    if (!isDisposed) {
      _nextPageParam = initialPageParam;
      _previousPageParam = initialPageParam;
      hasNextPage.value = true;
      hasPreviousPage.value = false;
      isFetchingNextPage.value = false;
      isFetchingPreviousPage.value = false;
    }
    super.reset();
  }

  @override
  void onClose() {
    _cancelPageRequest(isNext: true, reason: 'Query disposed');
    _cancelPageRequest(isNext: false, reason: 'Query disposed');
    isFetchingNextPage.dispose();
    isFetchingPreviousPage.dispose();
    hasNextPage.dispose();
    hasPreviousPage.dispose();
    super.onClose();
  }
}
