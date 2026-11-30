// test/query/zen_query_client_partial_config_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';

void main() {
  setUp(() async {
    await Zen.init(registerDevTools: false);
    ZenQueryCache.instance.configureForTesting(useRealTimers: false);
  });

  tearDown(Zen.reset);

  group('ZenQueryClient true partial-override ZenQueryConfig', () {
    test(
        'passing a partial ZenQueryConfig(persist: true) preserves all ZenQueryClient defaults',
        () {
      Zen.put(
        const ZenQueryClient(
          defaultOptions: ZenQueryClientOptions(
            queries: ZenQueryConfig(
              staleTime: Duration(minutes: 10),
              cacheTime: Duration(minutes: 30),
              refetchOnMount: RefetchBehavior.always,
              refetchOnFocus: RefetchBehavior.always,
              refetchOnReconnect: RefetchBehavior.never,
              networkMode: NetworkMode.offlineFirst,
              enableBackgroundRefetch: true,
              retryCount: 1,
              retryDelay: Duration(milliseconds: 50),
              maxRetryDelay: Duration(seconds: 10),
              retryBackoffMultiplier: 3.0,
              exponentialBackoff: false,
              retryWithJitter: false,
              retryWhenOnline: true,
              autoPauseOnBackground: true,
              refetchOnResume: true,
            ),
          ),
        ),
      );

      final query = ZenQuery<String>(
        queryKey: 'partial:persist-only',
        fetcher: (_) async => 'ok',
        config: const ZenQueryConfig(
          persist: true,
          refetchOnMount: RefetchBehavior.never,
        ),
      );

      // Explicitly overridden fields take precedence
      expect(query.config.persist, true);
      expect(query.config.refetchOnMount, RefetchBehavior.never);

      // Omitted fields preserve ZenQueryClient defaults (NOT clobbered!)
      expect(query.config.staleTime, const Duration(minutes: 10));
      expect(query.config.cacheTime, const Duration(minutes: 30));
      expect(query.config.refetchOnFocus, RefetchBehavior.always);
      expect(query.config.refetchOnReconnect, RefetchBehavior.never);
      expect(query.config.networkMode, NetworkMode.offlineFirst);
      expect(query.config.enableBackgroundRefetch, true);
      expect(query.config.retryCount, 1);
      expect(query.config.retryDelay, const Duration(milliseconds: 50));
      expect(query.config.maxRetryDelay, const Duration(seconds: 10));
      expect(query.config.retryBackoffMultiplier, 3.0);
      expect(query.config.exponentialBackoff, false);
      expect(query.config.retryWithJitter, false);
      expect(query.config.retryWhenOnline, true);
      expect(query.config.autoPauseOnBackground, true);
      expect(query.config.refetchOnResume, true);

      query.dispose();
    });

    test(
        'explicitly passing library default value (30s) still overrides custom client default (10m)',
        () {
      Zen.put(
        const ZenQueryClient(
          defaultOptions: ZenQueryClientOptions(
            queries: ZenQueryConfig(
              staleTime: Duration(minutes: 10),
              retryCount: 5,
            ),
          ),
        ),
      );

      final query = ZenQuery<String>(
        queryKey: 'partial:explicit-default',
        fetcher: (_) async => 'ok',
        config: const ZenQueryConfig(
          staleTime: Duration(seconds: 30),
          retryCount: 3,
          refetchOnMount: RefetchBehavior.never,
        ),
      );

      expect(query.config.staleTime, const Duration(seconds: 30));
      expect(query.config.retryCount, 3);
      query.dispose();
    });

    test('copyWith() and cast<R>() preserve unset partial-override fields', () {
      const clientDefaults = ZenQueryConfig(
        staleTime: Duration(minutes: 5),
        retryCount: 7,
      );

      final partial = const ZenQueryConfig<dynamic>(persist: true)
          .copyWith(autoPauseOnBackground: true)
          .cast<String>();

      final merged = clientDefaults.cast<String>().merge(partial);
      expect(merged.persist, true);
      expect(merged.autoPauseOnBackground, true);
      expect(merged.staleTime, const Duration(minutes: 5));
      expect(merged.retryCount, 7);
    });
  });
}
