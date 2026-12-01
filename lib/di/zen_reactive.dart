// lib/di/zen_reactive.dart
import 'package:flutter/foundation.dart';

/// Enhanced subscription with automatic cleanup and state tracking.
///
/// Deprecated: Unused legacy subscription wrapper from the removed
/// `ZenReactiveSystem`. Use `ZenWorker` or `controller.addDisposer()` instead.
@Deprecated(
  'Unused legacy subscription wrapper. Use ZenWorker or controller.addDisposer() '
  'instead. Will be removed in v3.0.0.',
)
class ZenSubscription {
  final VoidCallback _dispose;
  bool _isDisposed = false;

  ZenSubscription(this._dispose);

  /// Close the subscription and clean up resources
  void close() {
    if (!_isDisposed) {
      _dispose();
      _isDisposed = true;
    }
  }

  /// Check if subscription is disposed
  bool get isDisposed => _isDisposed;

  /// Dispose when not needed anymore (alias for close)
  void dispose() => close();
}
