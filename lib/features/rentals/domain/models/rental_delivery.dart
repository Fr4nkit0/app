import 'package:flutter/foundation.dart';

import 'package:app/features/sales/domain/same_day.dart';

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

/// One product line of a [RentalDeliveryRecord], named for display.
@immutable
class RentalDeliveryRecordLine {
  const RentalDeliveryRecordLine({
    required this.productName,
    required this.quantity,
  });

  final String productName;
  final int quantity;
}

/// A rental delivery as a visit lists it in its record (S8): its lines by
/// product name, whether it still counts and whether the server refused it.
@immutable
class RentalDeliveryRecord {
  const RentalDeliveryRecord({
    required this.id,
    required this.date,
    required this.lines,
    this.isCancelled = false,
    this.isRejected = false,
  });

  final String id;
  final DateTime date;
  final List<RentalDeliveryRecordLine> lines;
  final bool isCancelled;

  /// The server refused it: its units were already given back, so it
  /// cannot be cancelled.
  final bool isRejected;

  /// Only a delivery of [now]'s day that still counts and the server did
  /// not refuse can be cancelled, like a sale.
  bool isCancellableOn(DateTime now) =>
      !isCancelled && !isRejected && isSameDay(date, now);
}
