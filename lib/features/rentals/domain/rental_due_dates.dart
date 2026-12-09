import 'package:flutter/foundation.dart';

import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/rental_dates.dart';

/// Up to when a rental is paid and when it falls due next (S6, #7), as
/// 'YYYY-MM-DD'.
@immutable
class RentalDueDates {
  const RentalDueDates({required this.paidUntil, required this.nextDue});

  /// From what the server says of [rental] (`paid_until`, `next_due_on`,
  /// `prepaid_periods`) plus the [unpushedPeriods] of its prepayments the
  /// server does not hold yet: those advance the next due date that many
  /// periods on the charge day, and the rental is paid until the day before
  /// (the optimistic value until the server answers). Nothing without a
  /// charge day.
  factory RentalDueDates.of(CustomerRental rental, {int unpushedPeriods = 0}) {
    final nextCharge = rental.nextChargeOn;
    if (!rental.hasChargeDate || nextCharge == null) {
      return const RentalDueDates(paidUntil: null, nextDue: null);
    }
    final serverPrepaid = rental.prepaidPeriods ?? 0;
    final chargeDay = rental.chargeDay ?? DateTime.parse(nextCharge).day;
    String advance(String from, int months) =>
        dayString(addMonthsOnDay(DateTime.parse(from), months, chargeDay));
    final serverNextDue =
        rental.nextDueOn ?? advance(nextCharge, serverPrepaid);
    if (unpushedPeriods <= 0) {
      return RentalDueDates(
        paidUntil:
            rental.paidUntil ??
            (serverPrepaid > 0 ? _dayBefore(serverNextDue) : null),
        nextDue: serverNextDue,
      );
    }
    final nextDue = advance(serverNextDue, unpushedPeriods);
    return RentalDueDates(paidUntil: _dayBefore(nextDue), nextDue: nextDue);
  }

  /// The last day covered; null when nothing is paid ahead.
  final String? paidUntil;

  /// The first day the rental falls due again.
  final String? nextDue;

  /// "Pagado hasta 14/03"; null without [paidUntil].
  String? get paidUntilText =>
      paidUntil == null ? null : 'Pagado hasta ${_short(paidUntil!)}';

  /// "Próximo vencimiento 15/03"; null without [nextDue].
  String? get nextDueText =>
      nextDue == null ? null : 'Próximo vencimiento ${_short(nextDue!)}';

  static String _dayBefore(String day) {
    final d = DateTime.parse(day);
    return dayString(DateTime(d.year, d.month, d.day - 1));
  }

  /// "dd/MM" of a 'YYYY-MM-DD'.
  static String _short(String day) =>
      '${day.substring(8, 10)}/${day.substring(5, 7)}';

  @override
  bool operator ==(Object other) =>
      other is RentalDueDates &&
      other.paidUntil == paidUntil &&
      other.nextDue == nextDue;

  @override
  int get hashCode => Object.hash(paidUntil, nextDue);

  @override
  String toString() => 'RentalDueDates($paidUntil, $nextDue)';
}
