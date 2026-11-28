import 'package:flutter/foundation.dart';

/// A customer's monthly subscription to a rental product (the dispenser),
/// charged by the server on [nextChargeOn]. Only active ones are shown.
@immutable
class CustomerRental {
  const CustomerRental({
    required this.id,
    required this.customerId,
    required this.productId,
    required this.productName,
    required this.startedOn,
    this.nextChargeOn,
  });

  /// Local id.
  final String id;
  final String customerId;

  /// Local id of the rental product.
  final String productId;
  final String productName;

  /// 'YYYY-MM-DD'.
  final String startedOn;

  /// 'YYYY-MM-DD' of the next charge, when the server set one.
  final String? nextChargeOn;
}
