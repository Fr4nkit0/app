/// The day a transfer was made or notified, apart from the moment the
/// payment is registered (S1, #15): the office reconciles the bank with it.
///
/// Only a transfer payment carries it. It is a date with no time, kept at
/// local midnight; it cannot be after the payment's day nor more than
/// [maxDaysBefore] days before it, the same rules as the server.
abstract final class TransferDate {
  /// How many days before the payment a transfer may be dated (L20).
  static const maxDaysBefore = 30;

  static const afterPayment =
      'La fecha de la transferencia no puede ser posterior al pago.';
  static const tooOld =
      'La fecha de la transferencia no puede ser de más de $maxDaysBefore '
      'días antes del pago.';

  /// [moment]'s day at local midnight.
  static DateTime dayOf(DateTime moment) =>
      DateTime(moment.year, moment.month, moment.day);

  /// The latest day a transfer paid at [paidAt] may have: that same day.
  static DateTime latestFor(DateTime paidAt) => dayOf(paidAt);

  /// The earliest day a transfer paid at [paidAt] may have.
  static DateTime earliestFor(DateTime paidAt) =>
      DateTime(paidAt.year, paidAt.month, paidAt.day - maxDaysBefore);

  /// Why [transferDate] cannot date a transfer paid at [paidAt]; null when
  /// it can.
  static String? problem(DateTime transferDate, {required DateTime paidAt}) {
    final day = dayOf(transferDate);
    if (day.isAfter(latestFor(paidAt))) return afterPayment;
    if (day.isBefore(earliestFor(paidAt))) return tooOld;
    return null;
  }

  /// "YYYY-MM-DD", as the server reads `payments.transfer_date`.
  static String toWire(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';

  static final _wire = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// The day a "YYYY-MM-DD" [value] names; null for anything else.
  static DateTime? fromWire(Object? value) {
    if (value is! String) return null;
    final match = _wire.firstMatch(value);
    if (match == null) return null;
    return DateTime(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
    );
  }

  /// "Transferido el 02/12" when [transferDate] is not the day the payment
  /// was registered at [registeredAt]; null otherwise.
  static String? transferredOnLabel(
    DateTime? transferDate, {
    required DateTime registeredAt,
  }) {
    if (transferDate == null) return null;
    final day = dayOf(transferDate);
    if (day == dayOf(registeredAt)) return null;
    final dd = day.day.toString().padLeft(2, '0');
    final mm = day.month.toString().padLeft(2, '0');
    return 'Transferido el $dd/$mm';
  }
}
