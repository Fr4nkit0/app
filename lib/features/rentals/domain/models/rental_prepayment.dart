import 'package:flutter/foundation.dart';

/// How a rental prepayment was paid (S6, #7); [wireName] is what the server
/// reads and returns in `payment_method`. [mixed] (field test 8, S4) is
/// part cash and part transfer: it travels without `payment_method`, as
/// `cash_amount` and `transfer_amount`, and comes back as 'MIXED'.
enum RentalPrepaymentMethod {
  cash('CASH', 'Efectivo'),
  transfer('TRANSFER', 'Transferencia'),
  mixed('MIXED', 'Mixto');

  const RentalPrepaymentMethod(this.wireName, this.label);

  final String wireName;
  final String label;

  /// `TRANSFER` and `MIXED` (any case) read as themselves; anything else
  /// reads as cash.
  static RentalPrepaymentMethod fromWire(Object? value) {
    final wire = '$value'.toUpperCase();
    for (final method in values) {
      if (method.wireName == wire) return method;
    }
    return cash;
  }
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
    this.cashAmount,
    this.transferAmount,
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

  /// Whole pesos paid in cash of a [RentalPrepaymentMethod.mixed] one; null
  /// on a single method.
  final int? cashAmount;

  /// Whole pesos paid by transfer of a [RentalPrepaymentMethod.mixed] one;
  /// null on a single method.
  final int? transferAmount;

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

  /// Whole pesos paid by [paidBy], like the server's `amountIn`: the whole
  /// [amount] for its own method, a mixed one's part for cash or transfer,
  /// 0 otherwise.
  int amountIn(RentalPrepaymentMethod paidBy) => switch ((method, paidBy)) {
    (final own, final asked) when own == asked => amount,
    (RentalPrepaymentMethod.mixed, RentalPrepaymentMethod.cash) =>
      cashAmount ?? 0,
    (RentalPrepaymentMethod.mixed, RentalPrepaymentMethod.transfer) =>
      transferAmount ?? 0,
    _ => 0,
  };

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
      other.cashAmount == cashAmount &&
      other.transferAmount == transferAmount &&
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
    cashAmount,
    transferAmount,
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
