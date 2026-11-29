import 'package:flutter/foundation.dart';

/// A rental product the driver can start for a customer (S17 a): what it
/// lends (its container type) and the units of another product it includes
/// every month (the 4 bidones).
@immutable
class RentalOffer {
  const RentalOffer({
    required this.productId,
    required this.productName,
    this.containerType,
    this.includedProductId,
    this.includedProductName,
    this.includedQuantity = 0,
  });

  /// Local id of the rental product.
  final String productId;
  final String productName;

  /// Catalog code of the container it lends (the Frío y Calor dispenser);
  /// null when the catalog lacks it.
  final String? containerType;

  /// Local id of the included product; null without an inclusion.
  final String? includedProductId;
  final String? includedProductName;

  /// Units of [includedProductId] credited when it starts.
  final int includedQuantity;

  @override
  bool operator ==(Object other) =>
      other is RentalOffer &&
      other.productId == productId &&
      other.productName == productName &&
      other.containerType == containerType &&
      other.includedProductId == includedProductId &&
      other.includedProductName == includedProductName &&
      other.includedQuantity == includedQuantity;

  @override
  int get hashCode => Object.hash(
    productId,
    productName,
    containerType,
    includedProductId,
    includedProductName,
    includedQuantity,
  );
}
