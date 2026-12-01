import 'package:flutter/widgets.dart';
import '../../core/zen_config.dart';
import '../../core/zen_logger.dart';
import '../../core/zen_metrics.dart';
import '../../reactive/core/rx_tracking.dart';
import '../../reactive/core/rx_value.dart';

/// The canonical Zenify reactive observer widget.
///
/// Automatically rebuilds when any reactive value (`.obs()`) accessed inside
/// [builder] changes. Tracks dependencies automatically — no manual subscription
/// management needed.
///
/// Example:
/// ```dart
/// final count = 0.obs();
///
/// ZenObserver(() => Text('Count: ${count.value}'))
/// ```
///
/// For multi-controller granular rebuilds use [ZenUpdater] instead.
class ZenObserver extends StatefulWidget {
  final Widget Function() builder;

  /// When `true`, suppresses the "No tracked values" warning that fires when
  /// the builder contains only null-guarded Rx accesses (e.g. `ctrl?.value`).
  ///
  /// Use this in widgets where the controller may legitimately be null during
  /// an early build (e.g. a ZenProvider is still initialising).
  final bool suppressEmptyWarning;

  const ZenObserver(this.builder,
      {super.key, this.suppressEmptyWarning = false});

  @override
  State<ZenObserver> createState() => _ZenObserverState();
}

class _ZenObserverState extends State<ZenObserver> {
  // Track ValueNotifiers (Rx values) accessed in the build method
  final Set<ValueNotifier> _trackedValues = {};
  int _buildCount = 0;

  @override
  void initState() {
    super.initState();
    ZenLogger.logRxTracking('ZenObserver widget initialized');
  }

  @override
  void dispose() {
    _removeListeners();
    super.dispose();
  }

  void _removeListeners() {
    for (final value in _trackedValues) {
      if (value is Rx && value.isDisposed) continue;
      try {
        value.removeListener(_onValueChanged);
        // coverage:ignore-start
      } catch (_) {
        // Ignore if a non-Rx ValueNotifier was already disposed
      }
      // coverage:ignore-end
    }
    _trackedValues.clear();
  }

  void _onValueChanged() {
    if (mounted) {
      ZenLogger.logRxTracking('ZenObserver widget scheduling rebuild');
      setState(() {});
    }
  }

  // Add a value to track for reactivity
  void _trackValue(ValueNotifier value) {
    if (!_trackedValues.contains(value)) {
      _trackedValues.add(value);
      value.addListener(_onValueChanged);

      ZenLogger.logRxTracking('Tracking a new value: ${value.runtimeType}');
    }
  }

  @override
  Widget build(BuildContext context) {
    // Reset tracking before each build so conditional branches never hold stale listeners
    _removeListeners();

    if (ZenConfig.enablePerformanceMetrics) {
      ZenMetrics.startTiming('obx.build'); // coverage:ignore-line
      _buildCount++; // coverage:ignore-line
      ZenMetrics.recordCounterValue(
          'obx.buildCount', _buildCount); // coverage:ignore-line
    }

    // Push tracker onto the tracking stack to capture Rx values accessed in builder
    RxTracking.setTracker(_trackValue);

    Widget result;
    try {
      result = widget.builder();
    } finally {
      RxTracking.clearTracker();

      if (ZenConfig.enablePerformanceMetrics) {
        ZenMetrics.stopTiming('obx.build'); // coverage:ignore-line
      }
    }

    if (_trackedValues.isEmpty && !widget.suppressEmptyWarning) {
      ZenLogger.logWarning(// coverage:ignore-line
          "No tracked Rx values found in ZenObserver — reactivity won't trigger. "
          'Read an observable (e.g. rx.value) directly inside the builder, or '
          'pass suppressEmptyWarning: true if the access is intentionally conditional.');
    }

    return result;
  }
}
