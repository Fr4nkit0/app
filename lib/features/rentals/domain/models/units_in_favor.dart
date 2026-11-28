import 'package:flutter/foundation.dart';

/// Units of a product a customer holds in their favor: already paid for and
/// not taken yet (the rental's bidones). They never expire.
@immutable
class UnitsInFavor {
  const UnitsInFavor({
    required this.productId,
    required this.productName,
    required this.units,
  });

  /// Local id of the product.
  final String productId;
  final String productName;

  /// May be negative when the customer took more than they had.
  final int units;

  @override
  bool operator ==(Object other) =>
      other is UnitsInFavor &&
      other.productId == productId &&
      other.productName == productName &&
      other.units == units;

  @override
  int get hashCode => Object.hash(productId, productName, units);
}
