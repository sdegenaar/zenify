import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:zenify/zenify.dart';

import '../../shared/widgets/code_snippet.dart';
import '../../shared/widgets/demo_section.dart';
import '../../shared/widgets/showcase_style.dart';

/// Repository contract overridden in the right-hand [ZenRootScope].
abstract class TenantRepository {
  String get environmentLabel;
  String get badgeText;
  Color get accentColor;
  String fetchBanner(int count);
}

class LiveTenantRepository implements TenantRepository {
  const LiveTenantRepository();

  @override
  String get environmentLabel => 'Production API';

  @override
  String get badgeText => 'LIVE';

  @override
  Color get accentColor => Colors.indigo;

  @override
  String fetchBanner(int count) => 'Live response (#$count)';
}

class FakeTenantRepository implements TenantRepository {
  const FakeTenantRepository();

  @override
  String get environmentLabel => 'ZenOverride.value Fake';

  @override
  String get badgeText => 'OVERRIDDEN';

  @override
  Color get accentColor => Colors.teal;

  @override
  String fetchBanner(int count) => 'Instant fake (#$count)';
}

class TenantModule extends ZenModule {
  @override
  String get name => 'TenantModule';

  @override
  void register(ZenScope scope) {
    scope.put<TenantRepository>(const LiveTenantRepository());
    scope.put<TenantController>(
      TenantController(repository: scope.find<TenantRepository>()),
    );
  }
}

class TenantController extends ZenController {
  final TenantRepository repository;
  final count = 0.obs();
  final StreamController<String> _streamController =
      StreamController<String>.broadcast();

  late final ZenQuery<String> failingQuery;
  late final ZenStreamQuery<String> errorStreamQuery;
  late final ZenMutation<String, String> failingMutation;

  TenantController({required this.repository});

  @override
  void onInit() {
    super.onInit();

    failingQuery = query<String>(
      queryKey: 'demo:failing_query',
      enabled: false,
      config: const ZenQueryConfig(
        retryCount: 0,
        refetchOnMount: RefetchBehavior.never,
      ),
      fetcher: (_) async {
        throw StateError('Simulated 503 from ${repository.badgeText}');
      },
    );

    errorStreamQuery = streamQuery<String>(
      queryKey: 'demo:stream_health',
      streamFn: () => _streamController.stream,
    );

    failingMutation = mutation<String, String>(
      mutationKey: 'demo:submit_order',
      mutationFn: (payload) async {
        throw StateError('Rejected "$payload" (${repository.badgeText})');
      },
    );
  }

  void increment() => count.value++;

  Future<void> triggerQueryError() async {
    try {
      await failingQuery.fetch(force: true);
    } catch (_) {
      // Observed automatically by ZenContainerObserver.onQueryError
    }
  }

  void triggerStreamError() {
    _streamController.addError(
      StateError('Socket disconnect (${repository.badgeText})'),
    );
  }

  Future<void> triggerMutationError() async {
    try {
      await failingMutation.mutate('order-42');
    } catch (_) {
      // Observed automatically by ZenContainerObserver.onMutationError
    }
  }

  @override
  void onClose() {
    _streamController.close();
    super.onClose();
  }
}

class _TransientChildController extends ZenController {}

@immutable
class _ObserverEvent {
  final String kind;
  final String message;
  final Color color;
  final String timestamp;

  const _ObserverEvent({
    required this.kind,
    required this.message,
    required this.color,
    required this.timestamp,
  });
}

/// [ZenContainerObserver] forwarding lifecycle & error hooks into a
/// [ValueNotifier] safely (deferring notifications fired during Flutter's
/// persistent build phase).
class _LiveContainerObserver extends ZenContainerObserver {
  final ValueNotifier<List<_ObserverEvent>> events =
      ValueNotifier<List<_ObserverEvent>>(const []);
  final List<_ObserverEvent> _pending = [];
  bool _flushScheduled = false;
  bool _disposed = false;

  void _record(String kind, String message, Color color) {
    if (_disposed) return;
    final event = _ObserverEvent(
      kind: kind,
      message: message,
      color: color,
      timestamp: DateTime.now().toIso8601String().substring(11, 19),
    );
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      _pending.add(event);
      if (!_flushScheduled) {
        _flushScheduled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _flushScheduled = false;
          if (_disposed || _pending.isEmpty) return;
          final batch = List<_ObserverEvent>.from(_pending.reversed);
          _pending.clear();
          events.value = [...batch, ...events.value].take(30).toList();
        });
      }
    } else {
      events.value = [event, ...events.value].take(30).toList();
    }
  }

  void clear() {
    _pending.clear();
    if (!_disposed) {
      events.value = const [];
    }
  }

  void dispose() {
    _disposed = true;
    events.dispose();
  }

  @override
  void onScopeCreated(ZenScope scope) {
    _record(
      'SCOPE+',
      'Created "${scope.name ?? scope.id}"',
      Colors.green,
    );
  }

  @override
  void onScopeDisposed(ZenScope scope) {
    _record(
      'SCOPE-',
      'Disposed "${scope.name ?? scope.id}"',
      Colors.blueGrey,
    );
  }

  @override
  void onDependencyRegistered(
    ZenScope scope,
    Type type,
    Object? instance, {
    String? tag,
  }) {
    final suffix = tag != null ? ' (tag: $tag)' : '';
    _record(
      'DI+',
      '$type$suffix in "${scope.name ?? scope.id}"',
      Colors.indigo,
    );
  }

  @override
  void onDependencyDeleted(ZenScope scope, Type type, {String? tag}) {
    final suffix = tag != null ? ' (tag: $tag)' : '';
    _record(
      'DI-',
      '$type$suffix from "${scope.name ?? scope.id}"',
      Colors.orange,
    );
  }

  @override
  void onQueryError(ZenQuery query, Object error, StackTrace stackTrace) {
    _record('QUERY!', '${query.queryKey}: $error', Colors.red);
  }

  @override
  void onStreamQueryError(
    ZenStreamQuery query,
    Object error,
    StackTrace stackTrace,
  ) {
    _record('STREAM!', '${query.queryKey}: $error', Colors.deepOrange);
  }

  @override
  void onMutationError(
    ZenMutation mutation,
    Object error,
    StackTrace stackTrace,
  ) {
    _record(
      'MUT!',
      '${mutation.mutationKey ?? 'mutation'}: $error',
      Colors.purple,
    );
  }
}

/// Interactive v3.0.0 demo showcasing [ZenRootScope], [ZenRootScope.value],
/// [ZenOverride.value], and [ZenContainerObserver].
class ContainerIsolationDemoPage extends StatefulWidget {
  const ContainerIsolationDemoPage({super.key});

  @override
  State<ContainerIsolationDemoPage> createState() =>
      _ContainerIsolationDemoPageState();
}

class _ContainerIsolationDemoPageState
    extends State<ContainerIsolationDemoPage> {
  late final _LiveContainerObserver _observer;
  late final ZenContainer _borrowedContainer;
  bool _mountBorrowed = true;
  bool _mountChildScope = false;

  @override
  void initState() {
    super.initState();
    _observer = _LiveContainerObserver();
    _borrowedContainer = ZenContainer(
      name: 'BorrowedContainer',
      observers: [_observer],
    )..put<RxInt>(0.obs(), tag: 'borrowed_counter');
  }

  @override
  void dispose() {
    _borrowedContainer.dispose();
    _observer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Containers, Overrides & Observers'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildIntroBanner(context),
            const SizedBox(height: 24),
            DemoSection(
              title: '1. Side-by-Side Isolated ZenRootScope Trees',
              subtitle:
                  'Both cards run the exact same TenantModule and _TenantPanel '
                  'widget. The right tree swaps TenantRepository via '
                  'ZenOverride.value without touching the left tree.',
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: ZenRootScope(
                      name: 'LiveTree',
                      modules: [TenantModule()],
                      observers: [_observer],
                      child: _TenantPanel(
                        panelId: 'live',
                        showChildScope: _mountChildScope,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ZenRootScope(
                      name: 'OverrideTree',
                      modules: [TenantModule()],
                      overrides: [
                        ZenOverride.value<TenantRepository>(
                          const FakeTenantRepository(),
                        ),
                      ],
                      observers: [_observer],
                      child: const _TenantPanel(
                        panelId: 'override',
                        showChildScope: false,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(
                  key: const Key('toggle_child_scope_chip'),
                  selected: _mountChildScope,
                  label: Text(
                    _mountChildScope
                        ? 'Unmount Child Scope'
                        : 'Mount Child Scope',
                  ),
                  onSelected: (value) =>
                      setState(() => _mountChildScope = value),
                ),
              ],
            ),
            const SizedBox(height: 24),
            DemoSection(
              title: '2. Borrowed Container (ZenRootScope.value)',
              subtitle:
                  'Externally owned containers are NOT disposed on unmount — '
                  'increment the counter, unmount, and remount to keep its state.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    key: const Key('toggle_borrowed_switch'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Mount ZenRootScope.value subtree'),
                    value: _mountBorrowed,
                    onChanged: (v) => setState(() => _mountBorrowed = v),
                  ),
                  if (_mountBorrowed)
                    ZenRootScope.value(
                      container: _borrowedContainer,
                      child: const _BorrowedCounterCard(),
                    )
                  else
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: ShowcaseStyle.containerDecoration(
                        context,
                        color: Colors.grey,
                      ),
                      child: Text(
                        'Subtree unmounted — BorrowedContainer stays alive '
                        '(disposed: ${_borrowedContainer.isDisposed}).',
                        key: const Key('borrowed_unmounted_text'),
                        style: TextStyle(
                          fontSize: 12,
                          color: ShowcaseStyle.textMuted(context),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            DemoSection(
              title: '3. Live ZenContainerObserver Feed',
              subtitle:
                  'Structured lifecycle & error callbacks across every observed '
                  'container (Crashlytics / Sentry / analytics ready).',
              child: ValueListenableBuilder<List<_ObserverEvent>>(
                valueListenable: _observer.events,
                builder: (context, events, _) {
                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: ShowcaseStyle.containerDecoration(
                      context,
                      color: Colors.blueGrey,
                      radius: 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Events captured: ${events.length}',
                              key: const Key('observer_event_count'),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            const Spacer(),
                            TextButton.icon(
                              key: const Key('observer_clear_btn'),
                              onPressed: _observer.clear,
                              icon: const Icon(Icons.clear_all, size: 16),
                              label: const Text('Clear'),
                            ),
                          ],
                        ),
                        const Divider(height: 12),
                        if (events.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              'Interact with scopes or trigger an error above.',
                              style: TextStyle(
                                fontSize: 12,
                                color: ShowcaseStyle.textMuted(context),
                              ),
                            ),
                          )
                        else
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 240),
                            child: ListView.separated(
                              shrinkWrap: true,
                              itemCount: events.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 6),
                              itemBuilder: (context, index) {
                                final event = events[index];
                                final badgeColor = ShowcaseStyle.accentHeader(
                                  context,
                                  event.color,
                                );
                                return Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            event.color.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        event.kind,
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: badgeColor,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        '${event.timestamp}  ${event.message}',
                                        style: const TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 11,
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 24),
            const CodeSnippet(
              title: 'Zero-Singleton Testing & Observability',
              code: '''await tester.pumpWidget(
  ZenRootScope(
    modules: [TenantModule()],
    overrides: [
      ZenOverride.value<TenantRepository>(const FakeTenantRepository()),
    ],
    observers: [CrashlyticsObserver()],
    child: const TenantScreen(),
  ),
);''',
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildIntroBanner(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: ShowcaseStyle.containerDecoration(
        context,
        color: Colors.teal,
        radius: 12,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.layers_outlined,
            color: ShowcaseStyle.accentHeader(context, Colors.teal),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'New in v3.0.0: Each ZenRootScope owns a completely isolated '
              'ZenContainer (scopes, query cache, mutation queue, overrides, '
              'and observers) with zero global singleton leakage.',
              style: TextStyle(
                fontSize: 13,
                color: ShowcaseStyle.textPrimary(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Identical widget mounted inside both the live and overridden [ZenRootScope].
class _TenantPanel extends ZenView<TenantController> {
  final String panelId;
  final bool showChildScope;

  const _TenantPanel({
    required this.panelId,
    required this.showChildScope,
  });

  @override
  Widget build(BuildContext context, TenantController controller) {
    final repo = controller.repository;
    final accent = ShowcaseStyle.accentHeader(context, repo.accentColor);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: ShowcaseStyle.containerDecoration(
        context,
        color: repo.accentColor,
        radius: 12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: repo.accentColor.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              repo.badgeText,
              key: Key('tenant_${panelId}_badge'),
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: accent,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            repo.environmentLabel,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          ),
          const SizedBox(height: 8),
          ZenObserver(() {
            final value = controller.count.value;
            return Text(
              repo.fetchBanner(value),
              key: Key('tenant_${panelId}_banner'),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            );
          }),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonal(
              key: Key('tenant_${panelId}_inc_btn'),
              onPressed: controller.increment,
              child: const Text('Increment'),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              ActionChip(
                key: Key('tenant_${panelId}_query_err_btn'),
                label: const Text('Query!', style: TextStyle(fontSize: 11)),
                onPressed: controller.triggerQueryError,
                visualDensity: VisualDensity.compact,
              ),
              ActionChip(
                key: Key('tenant_${panelId}_stream_err_btn'),
                label: const Text('Stream!', style: TextStyle(fontSize: 11)),
                onPressed: controller.triggerStreamError,
                visualDensity: VisualDensity.compact,
              ),
              ActionChip(
                key: Key('tenant_${panelId}_mut_err_btn'),
                label: const Text('Mut!', style: TextStyle(fontSize: 11)),
                onPressed: controller.triggerMutationError,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          if (showChildScope) ...[
            const SizedBox(height: 8),
            ZenProvider.create<_TransientChildController>(
              create: _TransientChildController.new,
              scopeName: 'TransientChildScope',
              child: Builder(
                builder: (childContext) {
                  final scope = childContext.zenScope;
                  return Text(
                    'Active: ${scope?.name}',
                    key: const Key('transient_child_scope_label'),
                    style: TextStyle(
                      fontSize: 11,
                      fontStyle: FontStyle.italic,
                      color: accent,
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BorrowedCounterCard extends StatelessWidget {
  const _BorrowedCounterCard();

  @override
  Widget build(BuildContext context) {
    final counter = context.findInScope<RxInt>(tag: 'borrowed_counter');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: ShowcaseStyle.containerDecoration(
        context,
        color: Colors.deepPurple,
        radius: 10,
      ),
      child: Row(
        children: [
          Expanded(
            child: ZenObserver(
              () => Text(
                'Borrowed count: ${counter.value}',
                key: const Key('borrowed_counter_value'),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ),
          FilledButton.tonal(
            key: const Key('borrowed_inc_btn'),
            onPressed: () => counter.value++,
            child: const Text('+1'),
          ),
        ],
      ),
    );
  }
}
