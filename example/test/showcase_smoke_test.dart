import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zenify/zenify.dart';
import 'package:zenify_example/demos/02_reactivity/listener_selector_demo_page.dart';
import 'package:zenify_example/demos/04_scopes_and_di/container_isolation_demo_page.dart';
import 'package:zenify_example/main.dart';

void main() {
  testWidgets(
      'ZenifyShowcaseRoot boots inside isolated ZenRootScope with v3.0 cards',
      (tester) async {
    await tester.pumpWidget(
      ZenifyShowcaseRoot(
        storage: InMemoryStorage(),
        registerDevTools: false,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('v3.0.0 • Isolated Containers'), findsOneWidget);
    expect(find.text('1. Three-Step Counter'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('6. ZenListener & ZenSelector'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('6. ZenListener & ZenSelector'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('ZenRootScope, Overrides & Observers'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('ZenRootScope, Overrides & Observers'), findsOneWidget);
  });

  testWidgets('Three-Step Counter demo opens and increments without Zen.init()',
      (tester) async {
    await tester.pumpWidget(
      ZenifyShowcaseRoot(
        storage: InMemoryStorage(),
        registerDevTools: false,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('1. Three-Step Counter'));
    await tester.pumpAndSettle();

    expect(find.text('0'), findsWidgets);
    await tester.tap(find.byIcon(Icons.add).first);
    await tester.pump();
    expect(find.text('1'), findsWidgets);
  });

  testWidgets(
      'ZenListener triggers on milestone with zero child rebuilds & ZenSelector rebuilds only mutated slice',
      (tester) async {
    await tester.pumpWidget(
      ZenRootScope(
        name: 'ListenerSelectorTest',
        child: MaterialApp(
          home: ZenProvider.create(
            create: ListenerSelectorDemoController.new,
            child: const ListenerSelectorDemoPage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Baseline counts
    expect(find.text('Builds: 1'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('listener_log_header'))).data,
      'Listener Side-Effect Log (0)',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('selector_name_rebuilds'))).data,
      'Rebuilds: 1',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('selector_role_rebuilds'))).data,
      'Rebuilds: 1',
    );
    expect(
      tester
          .widget<Text>(
              find.byKey(const Key('selector_notifications_rebuilds')))
          .data,
      'Rebuilds: 1',
    );

    // +5 pts (10 -> 15): below 25 milestone, listener should NOT fire
    await tester.tap(find.byKey(const Key('add_5_points_btn')));
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('listener_log_header'))).data,
      'Listener Side-Effect Log (0)',
    );
    expect(find.text('Builds: 1'), findsOneWidget);

    // +25 pts (15 -> 40): crosses 25 milestone, listener fires, child stays at 1 build
    await tester.tap(find.byKey(const Key('add_25_points_btn')));
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('listener_log_header'))).data,
      'Listener Side-Effect Log (1)',
    );
    expect(find.text('Milestone! 40 pts (Bronze)'), findsOneWidget);
    expect(find.text('Builds: 1'), findsOneWidget);

    // Points rebuilt (10 -> 15 -> 40), while Name/Role/Notifications/Tier stayed untouched
    expect(
      tester
          .widget<Text>(find.byKey(const Key('selector_points_rebuilds')))
          .data,
      'Rebuilds: 3',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('selector_name_rebuilds'))).data,
      'Rebuilds: 1',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('selector_tier_rebuilds'))).data,
      'Rebuilds: 1',
    );

    // Scroll to selector buttons and cycle ONLY Name
    await tester.ensureVisible(find.byKey(const Key('cycle_name_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cycle_name_btn')));
    await tester.pump();

    expect(
      tester.widget<Text>(find.byKey(const Key('selector_name_value'))).data,
      'Grace Hopper',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('selector_name_rebuilds'))).data,
      'Rebuilds: 2',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('selector_role_rebuilds'))).data,
      'Rebuilds: 1',
    );
    expect(
      tester
          .widget<Text>(
              find.byKey(const Key('selector_notifications_rebuilds')))
          .data,
      'Rebuilds: 1',
    );

    // Increment ONLY Notifications
    await tester.tap(find.byKey(const Key('inc_notifications_btn')));
    await tester.pump();
    expect(
      tester
          .widget<Text>(
              find.byKey(const Key('selector_notifications_rebuilds')))
          .data,
      'Rebuilds: 2',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('selector_name_rebuilds'))).data,
      'Rebuilds: 2',
    );
  });

  testWidgets(
      'ContainerIsolationDemoPage isolates ZenRootScope trees, preserves ZenRootScope.value state, and logs ZenContainerObserver events',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ContainerIsolationDemoPage()),
    );
    // Pump twice so post-frame observer notifications flush cleanly
    await tester.pumpAndSettle();

    // Side-by-side isolation + ZenOverride.value
    expect(
      tester.widget<Text>(find.byKey(const Key('tenant_live_badge'))).data,
      'LIVE',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('tenant_override_badge'))).data,
      'OVERRIDDEN',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('tenant_live_banner'))).data,
      'Live response (#0)',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('tenant_override_banner'))).data,
      'Instant fake (#0)',
    );

    // Increment left only — right remains untouched
    await tester.tap(find.byKey(const Key('tenant_live_inc_btn')));
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('tenant_live_banner'))).data,
      'Live response (#1)',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('tenant_override_banner'))).data,
      'Instant fake (#0)',
    );

    // Mount and unmount transient child scope
    await tester.ensureVisible(
      find.byKey(const Key('toggle_child_scope_chip')),
    );
    await tester.tap(find.byKey(const Key('toggle_child_scope_chip')));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const Key('transient_child_scope_label')), findsOneWidget);

    await tester.tap(find.byKey(const Key('toggle_child_scope_chip')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('transient_child_scope_label')), findsNothing);

    // ZenRootScope.value preserves borrowed container state across unmount/remount
    await tester.ensureVisible(find.byKey(const Key('borrowed_inc_btn')));
    await tester.tap(find.byKey(const Key('borrowed_inc_btn')));
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('borrowed_counter_value'))).data,
      'Borrowed count: 1',
    );

    await tester.ensureVisible(find.byKey(const Key('toggle_borrowed_switch')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('toggle_borrowed_switch')));
    await tester.pumpAndSettle();
    expect(find.textContaining('disposed: false'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('toggle_borrowed_switch')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('toggle_borrowed_switch')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('borrowed_counter_value'))).data,
      'Borrowed count: 1',
    );

    // Clear observer log, then trigger Query!, Stream!, and Mut! errors
    await tester.ensureVisible(find.byKey(const Key('observer_clear_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('observer_clear_btn')));
    await tester.pump();
    expect(find.text('Events captured: 0'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const Key('tenant_live_query_err_btn')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tenant_live_query_err_btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('tenant_live_stream_err_btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('tenant_live_mut_err_btn')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('observer_event_count')));
    await tester.pumpAndSettle();

    expect(find.text('QUERY!'), findsOneWidget);
    expect(find.text('STREAM!'), findsOneWidget);
    expect(find.text('MUT!'), findsOneWidget);
  });
}
