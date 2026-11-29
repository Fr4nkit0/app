import 'package:flutter/foundation.dart';

/// One product of a rental delivery: [quantity] units taken from the
/// customer's units in favor.
@immutable
class RentalDeliveryLine {
  const RentalDeliveryLine({required this.productId, required this.quantity});

  /// Local id of the product.
  final String productId;
  final int quantity;
}

/// Units delivered to a customer fully paid with their units in favor
/// (S1): it has no sale, no payment and no customer account entry. It takes
/// the units in favor and the truck stock, and its containers move with it.
@immutable
class RentalDelivery {
  const RentalDelivery({
    required this.id,
    required this.customerId,
    required this.date,
    required this.lines,
    this.visitId,
    this.notes,
    this.cancelledAt,
  });

  final String id;
  final String customerId;
  final DateTime date;
  final List<RentalDeliveryLine> lines;

  /// The visit (its stop's id) it was made in; null off route.
  final String? visitId;
  final String? notes;
  final DateTime? cancelledAt;

  bool get isCancelled => cancelledAt != null;
}
