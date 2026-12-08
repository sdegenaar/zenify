// lib/widgets/components/zen_selector.dart
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Granular slice-selecting widget for any [ValueListenable] (`Rx<T>`,
/// `RxComputed<T>`, `query.data`, etc.).
///
/// Extracts a derived slice [R] via [selector] and only rebuilds [builder] when
/// the selected slice changes (using [equals] if provided, or `==` otherwise).
/// Ideal when holding immutable state models in an `Rx<State>` and rebuilding
/// leaf widgets strictly when their slice updates.
///
/// > **Note on mutable `Rx` collections (`RxList`, `RxMap`, `RxSet`):**
/// > Returning a mutated-in-place collection directly from [selector] compares
/// > the same reference to itself (`_selected == next` is always `true`) and
/// > skips rebuilds. Select an immutable value (e.g. `list.length`, `list.first`)
/// > or use `ZenObserver` for in-place reactive collections.
///
/// Example:
/// ```dart
/// ZenSelector<User, String>(
///   rx: controller.user,
///   selector: (user) => user.name,
///   builder: (context, name) => Text(name),
/// )
/// ```
class ZenSelector<T, R> extends StatefulWidget {
  /// Reactive source to listen to.
  final ValueListenable<T> rx;

  /// Pure function extracting the watched slice [R] from [T].
  final R Function(T value) selector;

  /// Builder invoked only when the selected slice changes.
  final Widget Function(BuildContext context, R selected) builder;

  /// Optional custom equality function comparing previous and next slices.
  final bool Function(R previous, R current)? equals;

  const ZenSelector({
    super.key,
    required this.rx,
    required this.selector,
    required this.builder,
    this.equals,
  });

  @override
  State<ZenSelector<T, R>> createState() => _ZenSelectorState<T, R>();
}

class _ZenSelectorState<T, R> extends State<ZenSelector<T, R>> {
  late R _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.selector(widget.rx.value);
    widget.rx.addListener(_handleChange);
  }

  void _handleChange() {
    final next = widget.selector(widget.rx.value);
    final unchanged = widget.equals != null
        ? widget.equals!(_selected, next)
        : _selected == next;
    if (!unchanged && mounted) {
      setState(() {
        _selected = next;
      });
    }
  }

  @override
  void didUpdateWidget(ZenSelector<T, R> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.rx, widget.rx)) {
      oldWidget.rx.removeListener(_handleChange);
      widget.rx.addListener(_handleChange);
    }
    _selected = widget.selector(widget.rx.value);
  }

  @override
  void dispose() {
    widget.rx.removeListener(_handleChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _selected);
}
