import 'package:material_ui/material_ui.dart';
import 'package:zenify/zenify.dart';
import '../../shared/models/product_model.dart';
import '../../shared/services/auth_service.dart';
import '../../shared/services/cart_service.dart';

/// Example widget demonstrating the v3.0 scoped `Service.of(context)` pattern.
///
/// Works seamlessly inside isolated [ZenRootScope] trees and widget tests with
/// [ZenOverride], without touching global `Zen.find()`.
class QuickCartButton extends StatelessWidget {
  final Product product;
  final VoidCallback? onAdded;

  const QuickCartButton({
    super.key,
    required this.product,
    this.onAdded,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.add_shopping_cart),
      onPressed: () async {
        // Resolve from the nearest ZenRootScope / ZenProvider in the tree
        final cart = CartService.of(context);
        await cart.addToCart(product);

        onAdded?.call();

        // Show feedback
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${product.name} added to cart'),
              duration: const Duration(seconds: 1),
              action: SnackBarAction(
                label: 'Cart (${cart.itemCount.value})',
                onPressed: () {
                  // Navigate to cart
                },
              ),
            ),
          );
        }
      },
      tooltip: 'Add to cart',
    );
  }
}

/// Example: Container-aware helper functions (zero global singleton coupling)
class CartHelper {
  /// Add product using an explicit [ZenContainer]
  static Future<void> quickAdd(ZenContainer container, Product product) async {
    final cart = container.find<CartService>();
    await cart.addToCart(product, quantity: 1);
    debugPrint(
        'Added ${product.name}. Cart now has ${cart.itemCount.value} items.');
  }

  /// Check if product is already in cart
  static bool isInCart(ZenContainer container, Product product) {
    return container
        .find<CartService>()
        .cartItems
        .value
        .any((item) => item.product.id == product.id);
  }

  /// Get total cart value for a given [ZenContainer]
  static double cartTotal(ZenContainer container) =>
      container.find<CartService>().totalPrice.value;
}

/// Example: Resolving services lazily from the controller's owning [ZenContainer]
class QuickBuyController extends ZenController {
  late final CartService _cart = container.find<CartService>();
  late final AuthService _auth = container.find<AuthService>();

  Future<void> buyNow(Product product) async {
    await _cart.addToCart(product);

    if (_auth.isAuthenticated.value) {
      await checkout();
    } else {
      debugPrint('Please log in first');
    }
  }

  Future<void> checkout() async {
    final items = _cart.cartItems.value;
    final total = _cart.totalPrice.value;

    debugPrint(
        'Checking out ${items.length} items for \$${total.toStringAsFixed(2)}');

    // Process payment...
    await Future.delayed(const Duration(seconds: 2));

    // Clear cart
    await _cart.clearCart();
  }
}
