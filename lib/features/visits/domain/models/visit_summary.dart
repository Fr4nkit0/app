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
    this.cancelledDeliveries = 0,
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

  /// Sales and rental deliveries of the visit that were cancelled.
  final int cancelledDeliveries;

  bool get hasSales => saleMethods.isNotEmpty;

  /// Whether the visit delivered anything: a sale or a rental delivery.
  bool get hasDeliveries => hasSales || rentalDeliveries > 0;

  /// Only a visit of today closed without a sale or a rental delivery and
  /// not rescheduled can change its outcome and notes.
  bool isEditableOn(DateTime now) {
    final reason = outcome;
    return _isOfToday(now) &&
        !hasDeliveries &&
        reason != null &&
        !reason.triggersReschedule;
  }

  /// Whether a delivered visit of today lost every delivery to
  /// cancellations, so the driver can register a new sale on it. A visit
  /// closed without outcome and nothing cancelled (the customer was
  /// disabled) cannot. The stop must not be rescheduled either; the caller
  /// checks its status.
  bool canSellAgainOn(DateTime now) =>
      _isOfToday(now) &&
      outcome == null &&
      !hasDeliveries &&
      cancelledDeliveries > 0;

  bool _isOfToday(DateTime now) {
    final at = arrivedAt?.toLocal();
    return visitId != null &&
        at != null &&
        at.year == now.year &&
        at.month == now.month &&
        at.day == now.day;
  }
}
