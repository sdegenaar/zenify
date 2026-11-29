// lib/reactive/core/rx_tracking.dart
import 'package:flutter/foundation.dart';
import '../../core/zen_logger.dart';

/// Internal stack-based tracking system for Rx values.
///
/// Uses a stack rather than a single global callback so nested tracking scopes
/// (e.g., an `RxComputed` initialized or re-evaluated inside a `ZenObserver`
/// build method, or nested `ZenObserver` widgets) never clobber the outer
/// tracker when the inner tracker finishes.
class RxTracking {
  RxTracking._(); // Private constructor to prevent instantiation // coverage:ignore-line

  // Stack of active tracker functions (top of stack is current tracker)
  static final List<void Function(ValueNotifier)> _trackerStack = [];

  /// Push a tracker onto the tracking stack, called by ZenObserver before building.
  static void setTracker(void Function(ValueNotifier) trackFunc) {
    _trackerStack.add(trackFunc);
    ZenLogger.logRxTracking('Tracker set');
  }

  /// Push a tracker that does not log tracking events.
  ///
  /// Used by `RxComputed` and silent dependency collection passes.
  static void setTrackerWithoutRebuild(void Function(ValueNotifier) trackFunc) {
    _trackerStack.add(trackFunc);
  }

  /// Pop the most recent tracker from the tracking stack.
  static void clearTracker() {
    if (_trackerStack.isNotEmpty) {
      _trackerStack.removeLast();
    }
    ZenLogger.logRxTracking('Tracker cleared');
  }

  /// Track an Rx value against the top tracker on the stack, if any.
  static void track(ValueNotifier value) {
    if (_trackerStack.isNotEmpty) {
      ZenLogger.logRxTracking('Tracking ${value.runtimeType}');
      _trackerStack.last(value);
    }
  }
}
