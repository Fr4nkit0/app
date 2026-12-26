import 'package:drift/drift.dart';

import 'package:app/core/services/database_mixins.dart';

/// Whole periods of a rental the customer paid ahead (S6, #7), recorded on
/// the device or downloaded. The money is earmarked for the rental, never
/// the customer's general credit (D1), and each period keeps the fee it was
/// paid at ([periodFee], D3).
///
/// A cancellation lives on the row ([cancelledAt], [cancellationReason]),
/// like a driver expense's: a prepayment is cancelled at most once and the
/// queued cancellation is keyed by the prepayment's id.
class RentalPrepaymentTable extends Table with Timestamps {
  @override
  String get tableName => 'rental_prepayments';

  late final prepaymentId = text().clientDefault(() => uuid.v4())();

  /// Local id of the rental (`customer_rentals.rental_id`).
  late final rentalId = text()();
  late final customerId = text()();

  /// 1..12.
  late final periods = integer()();

  /// Whole pesos of one period, locked when it was paid.
  late final periodFee = integer()();

  /// Whole pesos: [periods] × [periodFee].
  late final amount = integer()();

  /// `CASH`, `TRANSFER` or `MIXED` (RentalPrepaymentMethod wire name).
  late final paymentMethod = text()();

  /// Whole pesos paid in cash of a `MIXED` one (field test 8, S4); null on
  /// a single method.
  late final cashAmount = integer().nullable()();

  /// Whole pesos paid by transfer of a `MIXED` one (field test 8, S4); null
  /// on a single method.
  late final transferAmount = integer().nullable()();

  /// 'YYYY-MM-DD' of a transfer, or of the transfer part of a mixed one
  /// (S1, #15); null on cash.
  late final transferDate = text().nullable()();

  /// The visit (or stop being visited) it was recorded in, if any.
  late final visitId = text().nullable()();
  late final recordedAt = dateTime()();

  /// Periods the server already used; it can be cancelled only at 0 (D9).
  late final consumedPeriods = integer().withDefault(const Constant(0))();
  late final cancelledAt = dateTime().nullable()();
  late final cancellationReason = text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {prepaymentId};
}
