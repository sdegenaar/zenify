import 'package:flutter/widgets.dart';
import '../../controllers/zen_controller.dart';
import '../components/zen_view.dart';

/// Widget that provides a [ZenController] to a subtree via composition.
///
/// Resolves the controller strictly from the nearest [ZenProvider] ancestor
/// in the widget tree. Fails fast — throws [ZenControllerNotFoundException]
/// if the controller is not found, rather than rendering nothing silently.
///
/// ## Reactivity
///
/// [ZenConsumer] is NOT reactive by itself. It resolves the controller once
/// and provides it to the [builder]. For reactive rebuilds, use [ZenObserver]
/// (for `Rx<T>` values) or [ZenUpdater] (for `controller.update()` calls)
/// inside the builder:
///
/// ```dart
/// ZenConsumer<CartController>(
///   builder: (context, controller) => ZenObserver(
///     () => Text('\${controller.totalPrice.value}'),
///   ),
/// )
/// ```
///
/// ## Multi-Instance Safety
///
/// Because resolution uses [context.controller<T>()], this widget is fully
/// safe with multiple simultaneous instances — each resolves from its own
/// nearest scope.
class ZenConsumer<T extends ZenController> extends StatefulWidget {
  final Widget Function(BuildContext context, T dependency) builder;
  final String? tag;

  const ZenConsumer({
    super.key,
    required this.builder,
    this.tag,
  });

  @override
  State<ZenConsumer<T>> createState() => _ZenConsumerState<T>();
}

class _ZenConsumerState<T extends ZenController> extends State<ZenConsumer<T>> {
  T? _dependency;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dependency = context.controller<T>(tag: widget.tag);
  }

  @override
  void didUpdateWidget(ZenConsumer<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tag != widget.tag) {
      _dependency = context.controller<T>(tag: widget.tag);
    }
  }

  @override
  Widget build(BuildContext context) {
    assert(
      _dependency != null,
      'ZenConsumer<$T>: controller not found. '
      'Ensure ZenProvider.create<$T>() or ZenProvider(moduleBuilder: ...) exists above this widget.',
    );
    if (_dependency == null) return const SizedBox.shrink();
    return widget.builder(context, _dependency!);
  }
}
