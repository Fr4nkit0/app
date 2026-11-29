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
    this.startedOn,
    this.nextChargeOn,
  });

  /// Local id.
  final String id;
  final String customerId;

  /// Local id of the rental product.
  final String productId;
  final String productName;

  /// 'YYYY-MM-DD'; null while the admin has not set the charge day.
  final String? startedOn;

  /// 'YYYY-MM-DD' of the next charge; null while the admin has not set the
  /// charge day (the server charges nothing until then).
  final String? nextChargeOn;

  /// Active but without a charge day yet.
  bool get hasChargeDate => nextChargeOn != null && nextChargeOn!.length >= 10;
}
