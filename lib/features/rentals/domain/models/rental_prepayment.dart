import 'package:flutter/foundation.dart';

/// How a rental prepayment was paid (S6, #7); [wireName] is what the server
/// reads in `payment_method`.
enum RentalPrepaymentMethod {
  cash('CASH', 'Efectivo'),
  transfer('TRANSFER', 'Transferencia');

  const RentalPrepaymentMethod(this.wireName, this.label);

  final String wireName;
  final String label;

  /// Anything but `TRANSFER` (any case) reads as cash.
  static RentalPrepaymentMethod fromWire(Object? value) =>
      '$value'.toUpperCase() == transfer.wireName ? transfer : cash;
}

/// Whether a rental prepayment still counts (S6, #7).
enum RentalPrepaymentStatus {
  active,
  cancelled;

  /// `cancelled` in any case is cancelled; anything else is active.
  static RentalPrepaymentStatus fromWire(Object? value) =>
      '$value'.toLowerCase() == 'cancelled' ? cancelled : active;
}

/// Whole periods of a rental the customer paid ahead (S6, #7): [periods]
/// at the [periodFee] locked when paid (D3), earmarked for the rental and
/// never the customer's general credit (D1). The server uses them one per
/// charge ([consumedPeriods]); the phone may only cancel it while none was
/// used (D9), and never edits it.
@immutable
class RentalPrepayment {
  const RentalPrepayment({
    required this.id,
    required this.rentalId,
    required this.customerId,
    required this.periods,
    required this.periodFee,
    required this.amount,
    required this.method,
    required this.recordedAt,
    required this.status,
    this.transferDate,
    this.visitId,
    this.consumedPeriods = 0,
    this.pushed = false,
    this.cancelledAt,
    this.cancellationReason,
  });

  /// Client uuid, the server's idempotency key.
  final String id;

  /// Local id of the rental.
  final String rentalId;
  final String customerId;

  /// 1..12.
  final int periods;

  /// Whole pesos of one period.
  final int periodFee;

  /// Whole pesos: [periods] × [periodFee].
  final int amount;
  final RentalPrepaymentMethod method;

  /// The day of a transfer (S1, #15), at local midnight; null on cash.
  final DateTime? transferDate;

  /// The visit (or the stop being visited) it was recorded in.
  final String? visitId;
  final DateTime recordedAt;
  final RentalPrepaymentStatus status;
  final int consumedPeriods;

  /// Whether the server already holds it.
  final bool pushed;
  final DateTime? cancelledAt;
  final String? cancellationReason;

  /// Cancellable while active and no period was used (D9).
  bool get canCancel =>
      status == RentalPrepaymentStatus.active && consumedPeriods == 0;

  @override
  bool operator ==(Object other) =>
      other is RentalPrepayment &&
      other.id == id &&
      other.rentalId == rentalId &&
      other.customerId == customerId &&
      other.periods == periods &&
      other.periodFee == periodFee &&
      other.amount == amount &&
      other.method == method &&
      other.transferDate == transferDate &&
      other.visitId == visitId &&
      other.recordedAt == recordedAt &&
      other.status == status &&
      other.consumedPeriods == consumedPeriods &&
      other.pushed == pushed &&
      other.cancelledAt == cancelledAt &&
      other.cancellationReason == cancellationReason;

  @override
  int get hashCode => Object.hash(
    id,
    rentalId,
    customerId,
    periods,
    periodFee,
    amount,
    method,
    transferDate,
    visitId,
    recordedAt,
    status,
    consumedPeriods,
    pushed,
    cancelledAt,
    cancellationReason,
  );

  @override
  String toString() =>
      'RentalPrepayment($id, $periods × $periodFee, ${method.wireName}, '
      '${status.name}, consumed $consumedPeriods)';
}
