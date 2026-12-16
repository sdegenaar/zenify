import 'package:material_ui/material_ui.dart';
import 'package:zenify/zenify.dart';

import '../../shared/widgets/code_snippet.dart';
import '../../shared/widgets/demo_section.dart';
import '../../shared/widgets/showcase_style.dart';

/// Immutable state model used to demonstrate [ZenSelector] slice rebuilds
/// and [ZenListener] transition predicates.
@immutable
class DemoUserProfile {
  final String name;
  final String role;
  final int points;
  final int notifications;

  const DemoUserProfile({
    required this.name,
    required this.role,
    required this.points,
    required this.notifications,
  });

  String get tier {
    if (points >= 100) return 'Gold';
    if (points >= 50) return 'Silver';
    return 'Bronze';
  }

  DemoUserProfile copyWith({
    String? name,
    String? role,
    int? points,
    int? notifications,
  }) {
    return DemoUserProfile(
      name: name ?? this.name,
      role: role ?? this.role,
      points: points ?? this.points,
      notifications: notifications ?? this.notifications,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DemoUserProfile &&
          name == other.name &&
          role == other.role &&
          points == other.points &&
          notifications == other.notifications;

  @override
  int get hashCode => Object.hash(name, role, points, notifications);
}

/// Controller powering [ListenerSelectorDemoPage].
class ListenerSelectorDemoController extends ZenController {
  static const _names = [
    'Ada Lovelace',
    'Grace Hopper',
    'Alan Turing',
    'Margaret Hamilton',
  ];

  static const _roles = [
    'Staff Engineer',
    'Principal Architect',
    'Systems Lead',
    'Tech Lead',
  ];

  int _nameIndex = 0;
  int _roleIndex = 0;

  final profile = const DemoUserProfile(
    name: 'Ada Lovelace',
    role: 'Staff Engineer',
    points: 10,
    notifications: 0,
  ).obs();

  final listenerLog = <String>[].obs();

  void cycleName() {
    _nameIndex = (_nameIndex + 1) % _names.length;
    profile.value = profile.value.copyWith(name: _names[_nameIndex]);
  }

  void cycleRole() {
    _roleIndex = (_roleIndex + 1) % _roles.length;
    profile.value = profile.value.copyWith(role: _roles[_roleIndex]);
  }

  void addPoints(int delta) {
    profile.value = profile.value.copyWith(
      points: profile.value.points + delta,
    );
  }

  void incrementNotifications() {
    profile.value = profile.value.copyWith(
      notifications: profile.value.notifications + 1,
    );
  }

  void recordMilestone(int points, String tier) {
    final stamp = DateTime.now().toIso8601String().substring(11, 19);
    listenerLog.value = [
      '$stamp — Reached $points pts ($tier tier)',
      ...listenerLog.value.take(5),
    ];
  }

  void reset() {
    _nameIndex = 0;
    _roleIndex = 0;
    profile.value = const DemoUserProfile(
      name: 'Ada Lovelace',
      role: 'Staff Engineer',
      points: 10,
      notifications: 0,
    );
    listenerLog.value = const [];
  }
}

/// Interactive v3.0.0 demo showcasing [ZenListener] and [ZenSelector].
class ListenerSelectorDemoPage extends ZenView<ListenerSelectorDemoController> {
  const ListenerSelectorDemoPage({super.key});

  @override
  Widget build(
      BuildContext context, ListenerSelectorDemoController controller) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ZenListener & ZenSelector'),
        actions: [
          IconButton(
            key: const Key('listener_selector_reset_btn'),
            icon: const Icon(Icons.refresh),
            tooltip: 'Reset demo state',
            onPressed: controller.reset,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildIntroBanner(context),
            const SizedBox(height: 24),
            DemoSection(
              title: '1. ZenListener<T> (Zero Child Rebuilds)',
              subtitle:
                  'Runs side effects with BuildContext when listenWhen returns '
                  'true (every 25-point milestone) without ever rebuilding child.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ZenListener<DemoUserProfile>(
                    listen: controller.profile,
                    listenWhen: (prev, curr) =>
                        curr.points ~/ 25 > prev.points ~/ 25,
                    listener: (context, profile) {
                      controller.recordMilestone(profile.points, profile.tier);
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            content: Text(
                              'Milestone! ${profile.points} pts (${profile.tier})',
                            ),
                            duration: const Duration(seconds: 2),
                          ),
                        );
                    },
                    child: const _StaticListenerChild(),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        key: const Key('add_5_points_btn'),
                        onPressed: () => controller.addPoints(5),
                        icon: const Icon(Icons.add),
                        label: const Text('+5 pts (silent)'),
                      ),
                      FilledButton.icon(
                        key: const Key('add_25_points_btn'),
                        onPressed: () => controller.addPoints(25),
                        icon: const Icon(Icons.emoji_events_outlined),
                        label: const Text('+25 pts (milestone)'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ZenObserver(() {
                    final entries = controller.listenerLog.value;
                    return Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: ShowcaseStyle.containerDecoration(
                        context,
                        color: Colors.amber,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Listener Side-Effect Log (${entries.length})',
                            key: const Key('listener_log_header'),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: ShowcaseStyle.accentHeader(
                                context,
                                Colors.amber.shade800,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          if (entries.isEmpty)
                            Text(
                              'No milestones crossed yet. Cross 25, 50, 75, or 100 pts.',
                              style: TextStyle(
                                fontSize: 12,
                                color: ShowcaseStyle.textMuted(context),
                              ),
                            )
                          else
                            for (final entry in entries)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 2),
                                child: Text(
                                  entry,
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
            const SizedBox(height: 28),
            DemoSection(
              title: '2. ZenSelector<T, R> (Granular Slice Rebuilds)',
              subtitle:
                  'Each card watches a single slice of the same immutable '
                  'Rx<DemoUserProfile>. Mutating one field leaves every other '
                  'card\'s rebuild counter untouched.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonal(
                        key: const Key('cycle_name_btn'),
                        onPressed: controller.cycleName,
                        child: const Text('Cycle Name'),
                      ),
                      FilledButton.tonal(
                        key: const Key('cycle_role_btn'),
                        onPressed: controller.cycleRole,
                        child: const Text('Cycle Role'),
                      ),
                      FilledButton.tonal(
                        key: const Key('selector_add_points_btn'),
                        onPressed: () => controller.addPoints(10),
                        child: const Text('+10 Points'),
                      ),
                      FilledButton.tonal(
                        key: const Key('inc_notifications_btn'),
                        onPressed: controller.incrementNotifications,
                        child: const Text('+1 Notification'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    childAspectRatio: 1.55,
                    children: [
                      _SelectorSliceCard<String>(
                        label: 'Name',
                        color: Colors.indigo,
                        icon: Icons.person_outline,
                        rx: controller.profile,
                        selector: (p) => p.name,
                        valueKey: const Key('selector_name_value'),
                        rebuildsKey: const Key('selector_name_rebuilds'),
                      ),
                      _SelectorSliceCard<String>(
                        label: 'Role',
                        color: Colors.teal,
                        icon: Icons.badge_outlined,
                        rx: controller.profile,
                        selector: (p) => p.role,
                        valueKey: const Key('selector_role_value'),
                        rebuildsKey: const Key('selector_role_rebuilds'),
                      ),
                      _SelectorSliceCard<int>(
                        label: 'Points',
                        color: Colors.orange,
                        icon: Icons.stars_outlined,
                        rx: controller.profile,
                        selector: (p) => p.points,
                        format: (v) => '$v pts',
                        valueKey: const Key('selector_points_value'),
                        rebuildsKey: const Key('selector_points_rebuilds'),
                      ),
                      _SelectorSliceCard<int>(
                        label: 'Notifications',
                        color: Colors.purple,
                        icon: Icons.notifications_outlined,
                        rx: controller.profile,
                        selector: (p) => p.notifications,
                        format: (v) => '$v unread',
                        valueKey: const Key('selector_notifications_value'),
                        rebuildsKey:
                            const Key('selector_notifications_rebuilds'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _SelectorSliceCard<String>(
                    label: 'Derived Tier (rebuilds only at 50 / 100 pts)',
                    color: Colors.green,
                    icon: Icons.workspace_premium_outlined,
                    rx: controller.profile,
                    selector: (p) => p.tier,
                    equals: (prev, next) =>
                        prev.toLowerCase() == next.toLowerCase(),
                    valueKey: const Key('selector_tier_value'),
                    rebuildsKey: const Key('selector_tier_rebuilds'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            const CodeSnippet(
              title: 'Idiomatic v3.0.0 Usage',
              code: '''// 1. One-off side effects without rebuilding child
ZenListener<DemoUserProfile>(
  listen: controller.profile,
  listenWhen: (prev, curr) => curr.points ~/ 25 > prev.points ~/ 25,
  listener: (context, profile) => showMilestoneSnackBar(context, profile),
  child: const StaticSubtree(),
);

// 2. Rebuild strictly when a derived slice changes
ZenSelector<DemoUserProfile, String>(
  rx: controller.profile,
  selector: (profile) => profile.name,
  builder: (context, name) => Text(name),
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
        color: ShowcaseStyle.primaryColor,
        radius: 12,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.auto_awesome,
            color:
                ShowcaseStyle.accentHeader(context, ShowcaseStyle.primaryColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'New in v3.0.0: Separate imperative UI side effects (ZenListener) '
              'and fine-grained slice selection (ZenSelector) on any '
              'ValueListenable (Rx<T>, RxComputed<T>, query.status, query.data).',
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

/// Static child rendered inside [ZenListener] proving its build count stays at 1.
class _StaticListenerChild extends StatefulWidget {
  const _StaticListenerChild();

  @override
  State<_StaticListenerChild> createState() => _StaticListenerChildState();
}

class _StaticListenerChildState extends State<_StaticListenerChild> {
  int _buildCount = 0;

  @override
  Widget build(BuildContext context) {
    _buildCount++;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: ShowcaseStyle.containerDecoration(
        context,
        color: Colors.blue,
      ),
      child: Row(
        children: [
          const Icon(Icons.shield_outlined, color: Colors.blue),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Protected Listener Child',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(
                  'This subtree is never rebuilt when profile changes.',
                  style: TextStyle(
                    fontSize: 12,
                    color: ShowcaseStyle.textMuted(context),
                  ),
                ),
              ],
            ),
          ),
          Chip(
            label: Text(
              'Builds: $_buildCount',
              key: const Key('listener_child_builds'),
              style: const TextStyle(
                fontFamily: 'monospace',
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Slice card powered by [ZenSelector] with a live per-slice rebuild counter.
class _SelectorSliceCard<R> extends StatefulWidget {
  final String label;
  final Color color;
  final IconData icon;
  final Rx<DemoUserProfile> rx;
  final R Function(DemoUserProfile) selector;
  final bool Function(R previous, R current)? equals;
  final String Function(R value)? format;
  final Key valueKey;
  final Key rebuildsKey;

  const _SelectorSliceCard({
    required this.label,
    required this.color,
    required this.icon,
    required this.rx,
    required this.selector,
    this.equals,
    this.format,
    required this.valueKey,
    required this.rebuildsKey,
  });

  @override
  State<_SelectorSliceCard<R>> createState() => _SelectorSliceCardState<R>();
}

class _SelectorSliceCardState<R> extends State<_SelectorSliceCard<R>> {
  int _rebuilds = 0;

  @override
  Widget build(BuildContext context) {
    return ZenSelector<DemoUserProfile, R>(
      rx: widget.rx,
      selector: widget.selector,
      equals: widget.equals,
      builder: (context, selected) {
        _rebuilds++;
        final display = widget.format?.call(selected) ?? selected.toString();
        final accent = ShowcaseStyle.accentHeader(context, widget.color);
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: ShowcaseStyle.containerDecoration(
            context,
            color: widget.color,
            radius: 12,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(widget.icon, size: 16, color: accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      widget.label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: accent,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                display,
                key: widget.valueKey,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Rebuilds: $_rebuilds',
                key: widget.rebuildsKey,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  color: ShowcaseStyle.textMuted(context),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
