import 'package:flutter/foundation.dart';

import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/visits/domain/models/visit_outcome.dart';

/// What the visit to a closed stop recorded: how it ended, its sales, the
/// payments outside a sale and the containers returned.
@immutable
class VisitSummary {
  const VisitSummary({
    this.visitId,
    this.arrivedAt,
    this.notes,
    this.outcome,
    this.salesTotal = 0,
    this.saleMethods = const [],
    this.collected = 0,
    this.returned = 0,
    this.rentalDeliveries = 0,
  });

  /// The latest visit recorded at the stop.
  final String? visitId;

  final DateTime? arrivedAt;

  /// The driver's observations of the visit.
  final String? notes;

  /// Why the visit ended without a sale; null for a sale visit.
  final VisitOutcome? outcome;

  final int salesTotal;

  /// Payment methods of the sales, in sale order, without repeats.
  final List<PaymentMethod> saleMethods;

  /// Payments not tied to a sale, such as a debt payment.
  final int collected;

  /// Containers returned, of every type.
  final int returned;

  /// Rental deliveries of the visit that were not cancelled (S1, S8): units
  /// taken from the customer's units in favor, without a sale or an amount.
  final int rentalDeliveries;

  bool get hasSales => saleMethods.isNotEmpty;

  /// Whether the visit delivered anything: a sale or a rental delivery.
  bool get hasDeliveries => hasSales || rentalDeliveries > 0;

  /// Only a visit of today closed without a sale or a rental delivery and
  /// not rescheduled can change its outcome and notes.
  bool isEditableOn(DateTime now) {
    final at = arrivedAt?.toLocal();
    final reason = outcome;
    return visitId != null &&
        at != null &&
        at.year == now.year &&
        at.month == now.month &&
        at.day == now.day &&
        !hasDeliveries &&
        reason != null &&
        !reason.triggersReschedule;
  }
}
