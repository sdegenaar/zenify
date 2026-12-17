import 'package:flutter/widgets.dart';
import '../../controllers/zen_controller.dart';
import '../../core/zen_exception.dart';
import '../scope/zen_provider.dart';

/// Base class for screens, pages, and widgets that consume a [ZenController].
///
/// ## The Three-Step Pattern
///
/// ```
/// 1. Register  →  ZenRootScope(modules: [AppModule()])  // app-level root
///                  ZenProvider.create<T>(create: ...)   // route-level
///                  ZenProvider.scoped<T>(create: ...)   // route-level with DI
///                  ZenProvider(moduleBuilder: ...)      // feature module
///
/// 2. Consume   →  class MyPage extends ZenView<MyController>
///                   → controller injected into build() automatically
///
/// 3. React     →  ZenObserver / ZenListener / ZenSelector / ZenUpdater
/// ```
///
/// ## Controller Resolution
///
/// [ZenView] resolves its controller from the **nearest [ZenProvider] ancestor**
/// in the widget tree. There is no global fallback — if no scope is found, a
/// [ZenControllerNotFoundException] is thrown with a clear message telling you
/// exactly what to add.
///
/// ## Standard Usage — Route-level controller
///
/// Wrap the view in [ZenProvider.create] at the router / navigation callsite:
///
/// ```dart
/// // In your router:
/// ZenProvider.create<CartController>(
///   create: () => CartController(),
///   child: const CartPage(),
/// )
///
/// // The page — zero lookup code:
/// class CartPage extends ZenView<CartController> {
///   const CartPage({super.key});
///
///   @override
///   Widget build(BuildContext context, CartController controller) {
///     return ZenObserver(() => Text('${controller.itemCount.value} items'));
///   }
/// }
/// ```
///
/// ## Module Usage — Feature module with dependencies
///
/// ```dart
/// ZenProvider(
///   moduleBuilder: () => CartModule(),
///   child: const CartPage(),
/// )
/// ```
///
/// ## Which pattern to use?
///
/// | Situation | Pattern |
/// |---|---|
/// | App-level services (auth, analytics) | `ZenRootScope(modules: [AppModule()])` at app root |
/// | Route/feature-level controllers | `ZenProvider.create<T>` or `ZenProvider.scoped<T>` in router |
/// | Feature with multiple dependencies | `ZenRoute` / `ZenProvider(moduleBuilder: () => FeatureModule())` |
/// | App-level singleton (prototyping) | `Zen.put<T>(...)` at startup |
abstract class ZenView<T extends ZenController> extends Widget {
  const ZenView({super.key});

  /// Optional tag for disambiguating multiple registrations of the same type.
  String? get tag => null;

  /// Build the widget with the injected controller.
  ///
  /// The controller is resolved from the nearest [ZenProvider] ancestor.
  /// This method is called by the framework — do not call it directly.
  @protected
  Widget build(BuildContext context, T controller);

  @override
  Element createElement() => _ZenViewElement<T>(this);
}

class _ZenViewElement<T extends ZenController> extends ComponentElement {
  _ZenViewElement(ZenView<T> super.widget);

  /// Called when the parent provides a new [ZenView] widget configuration.
  ///
  /// `ComponentElement.update()` (the base) only sets `_widget` — it does NOT
  /// schedule a rebuild. `StatelessElement` and `StatefulElement` both override
  /// this to call `rebuild(force: true)`, which is what drives the normal
  /// Flutter widget update cycle. Without this override, when a parent rebuilds
  /// and provides a new [ZenView] instance (e.g. a new `IndexPage` with an
  /// updated `navigationShell`), the element's `build()` is never called, so
  /// the UI stays frozen with the old widget's data.
  @override
  void update(ZenView<T> newWidget) {
    super.update(newWidget);
    rebuild(force: true);
  }

  @override
  Widget build() {
    final zenWidget = widget as ZenView<T>;
    final controller = _resolveFromTree(zenWidget);
    return zenWidget.build(this, controller);
  }

  /// Resolves the controller strictly from the nearest [ZenProvider] in the tree.
  ///
  /// Throws [ZenControllerNotFoundException] with a helpful message if not found.
  T _resolveFromTree(ZenView<T> zenWidget) {
    final scope = mounted ? zenScope : null;
    if (scope != null) {
      final found = scope.findOrNull<T>(tag: zenWidget.tag);
      if (found != null) return found;
    }

    throw ZenControllerNotFoundException(
      typeName: T.toString(),
      customMessage: 'No $T found in the widget tree.',
    );
  }
}

/// Context extension for resolving a [ZenController] from within any widget.
///
/// Resolves strictly from the **nearest [ZenProvider] ancestor** in the widget
/// tree. There is no global fallback — if no scope is found the call throws a
/// [ZenControllerNotFoundException] with a clear, actionable message.
///
/// ```dart
/// final ctrl = context.controller<MyController>();
/// ```
///
/// For typed shorthand, define your own extension:
///
/// ```dart
/// extension CartContextExt on BuildContext {
///   CartController get cart => controller<CartController>();
/// }
///
/// // Then in any widget:
/// context.cart.checkout();
/// ```
extension ZenViewContextExtensions on BuildContext {
  /// Resolves a required [ZenController] from the nearest [ZenProvider] /
  /// [ZenRoute] / [ZenRootScope] ancestor, throwing
  /// [ZenControllerNotFoundException] if missing.
  ///
  /// When [listen] is `true` (default), registers an [InheritedWidget]
  /// dependency so the widget rebuilds if the ancestor scope instance changes.
  /// Pass `listen: false` in event callbacks (`onTap`, `onPressed`) or
  /// lifecycle methods (`initState`) to look up the controller without
  /// subscribing.
  T controller<T extends ZenController>({String? tag, bool listen = true}) {
    final found = controllerOrNull<T>(tag: tag, listen: listen);
    if (found != null) return found;

    throw ZenControllerNotFoundException(
      typeName: T.toString(),
      customMessage: 'No $T found in the widget tree.',
    );
  }

  /// Resolves an optional [ZenController] from the nearest [ZenProvider] /
  /// [ZenRoute] / [ZenRootScope] ancestor, returning `null` if no scope exists
  /// or [T] is not registered.
  ///
  /// Pass `listen: false` in event callbacks (`onTap`, `onPressed`) or
  /// lifecycle methods (`initState`).
  T? controllerOrNull<T extends ZenController>({
    String? tag,
    bool listen = true,
  }) {
    final scope = mounted ? ZenProvider.maybeOf(this, listen: listen) : null;
    return scope?.findOrNull<T>(tag: tag);
  }
}
