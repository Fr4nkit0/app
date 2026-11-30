import 'package:app/features/products/domain/models/product.dart';

class SaleItem {
  final Product product;
  final int quantity;

  /// Units of [quantity] taken from the customer's units in favor: they are
  /// delivered (stock and containers move by the whole [quantity]) but not
  /// charged. From 0 to [quantity].
  final int prepaidQuantity;

  const SaleItem({
    required this.product,
    required this.quantity,
    this.prepaidQuantity = 0,
  });

  /// The units charged.
  int get chargedQuantity => quantity - prepaidQuantity;

  /// What the line charges: the units not prepaid at the unit price.
  int get subtotal => product.price * chargedQuantity;

  SaleItem withPrepaid(int prepaid) =>
      SaleItem(product: product, quantity: quantity, prepaidQuantity: prepaid);
}
