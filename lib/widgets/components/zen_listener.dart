// lib/widgets/components/zen_listener.dart
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Side-effect listener widget for any [ValueListenable] (`Rx<T>`,
/// `RxComputed<T>`, `query.status`, `mutation.status`, etc.).
///
/// Runs [listener] with the current [BuildContext] and value whenever [listen]
/// emits a change matching [listenWhen] — **without rebuilding [child]**.
/// Ideal for one-off UI side effects such as navigation, dialogs, and toasts.
///
/// > **Note on mutable `Rx` collections (`RxList`, `RxMap`, `RxSet`):**
/// > In-place mutations (`list.add(x)`) notify with the same collection
/// > reference, so `previous` and `current` in [listenWhen] will be identical.
/// > For collection transitions, listen to an immutable `Rx<List<T>>` or derive
/// > a scalar `RxComputed` (e.g. `computed(() => items.length)`).
///
/// Example:
/// ```dart
/// ZenListener<String?>(
///   listen: controller.errorMessage,
///   listenWhen: (prev, curr) => curr != null && curr != prev,
///   listener: (context, message) => showToast(context, message!),
///   child: const CheckoutBody(),
/// )
/// ```
class ZenListener<T> extends StatefulWidget {
  /// The reactive source to observe (any [ValueListenable], such as `Rx<T>`).
  final ValueListenable<T> listen;

  /// Callback invoked with [BuildContext] and the new value when [listen] changes.
  final void Function(BuildContext context, T value) listener;

  /// Optional predicate deciding whether [listener] should fire for a transition
  /// from [previous] to [current]. Defaults to firing on every notification.
  final bool Function(T previous, T current)? listenWhen;

  /// If `true`, invokes [listener] once after the first frame with the initial value.
  final bool fireImmediately;

  /// The widget subtree rendered untouched (never rebuilt by [listen] changes).
  ///
  /// Optional when passing this listener into [ZenMultiListener] or placing it
  /// standalone in a widget list (renders [SizedBox.shrink] when omitted).
  final Widget? child;

  const ZenListener({
    super.key,
    required this.listen,
    required this.listener,
    this.listenWhen,
    this.fireImmediately = false,
    this.child,
  });

  ZenListener<T> _withChild(Widget child) => ZenListener<T>(
        key: key,
        listen: listen,
        listener: listener,
        listenWhen: listenWhen,
        fireImmediately: fireImmediately,
        child: child,
      );

  @override
  State<ZenListener<T>> createState() => _ZenListenerState<T>();
}

class _ZenListenerState<T> extends State<ZenListener<T>> {
  late T _previousValue;

  @override
  void initState() {
    super.initState();
    _previousValue = widget.listen.value;
    widget.listen.addListener(_handleChange);

    if (widget.fireImmediately) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          widget.listener(context, widget.listen.value);
        }
      });
    }
  }

  void _handleChange() {
    final current = widget.listen.value;
    final previous = _previousValue;
    _previousValue = current;

    if (!mounted) return;
    if (widget.listenWhen == null || widget.listenWhen!(previous, current)) {
      widget.listener(context, current);
    }
  }

  @override
  void didUpdateWidget(ZenListener<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.listen, widget.listen)) {
      oldWidget.listen.removeListener(_handleChange);
      _previousValue = widget.listen.value;
      widget.listen.addListener(_handleChange);
    }
  }

  @override
  void dispose() {
    widget.listen.removeListener(_handleChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child ?? const SizedBox.shrink();
}

/// Composes multiple [ZenListener] widgets without deep nesting.
///
/// Each entry in [listeners] preserves its own generic type,
/// [ZenListener.listenWhen] predicate, and [ZenListener.fireImmediately]
/// behavior, while [child] is never rebuilt when any listened value changes.
///
/// Example:
/// ```dart
/// ZenMultiListener(
///   listeners: [
///     ZenListener<String?>(
///       listen: controller.errorMessage,
///       listenWhen: (prev, curr) => curr != null && curr != prev,
///       listener: (context, message) => showToast(context, message!),
///     ),
///     ZenListener<bool>(
///       listen: controller.didSave,
///       listenWhen: (_, saved) => saved,
///       listener: (context, _) => Navigator.of(context).pop(),
///     ),
///   ],
///   child: const CheckoutBody(),
/// )
/// ```
class ZenMultiListener extends StatelessWidget {
  /// Listeners applied around [child] in declaration order (first is outermost).
  final List<ZenListener<dynamic>> listeners;

  /// The widget subtree rendered untouched by listener notifications.
  final Widget child;

  const ZenMultiListener({
    super.key,
    required this.listeners,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    Widget current = child;
    for (var i = listeners.length - 1; i >= 0; i--) {
      assert(
        listeners[i].child == null,
        'ZenListener passed to ZenMultiListener must not specify its own '
        'child; pass the shared child to ZenMultiListener instead.',
      );
      current = listeners[i]._withChild(current);
    }
    return current;
  }
}
