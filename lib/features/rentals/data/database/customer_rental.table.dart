import 'package:drift/drift.dart';
import 'package:app/core/services/database_mixins.dart';

/// A customer's monthly subscription to a rental product, charged by the
/// server; [enabled] true is an active subscription.
class CustomerRentalTable extends Table with Timestamps {
  @override
  String get tableName => 'customer_rentals';

  late final rentalId = text().clientDefault(() => uuid.v4())();
  late final customerId = text()();

  /// Local id of the rental product.
  late final productId = text()();

  /// 'YYYY-MM-DD'.
  late final startedOn = text().nullable()();

  /// 'YYYY-MM-DD' of the next monthly charge; null once ended.
  late final nextChargeOn = text().nullable()();

  /// When it was last registered or re-activated.
  late final activatedAt = dateTime().nullable()();
  late final endedAt = dateTime().nullable()();
  late final endReason = text().nullable()();

  /// Monthly fee in whole pesos of the whole rental (every dispenser), as
  /// the server charges it; null from a server that does not send it.
  late final fee = integer().nullable()();

  /// Dispensers the rental covers (S14), 1..20; 1 from a server that does
  /// not send it.
  late final quantity = integer().withDefault(const Constant(1))();

  /// Fee of one dispenser in whole pesos (`unit_fee`, S15); null from a
  /// server that does not send it.
  late final unitFee = integer().nullable()();

  /// Day of the month it is charged; null while undated.
  late final chargeDay = integer().nullable()();

  /// The last charges (max 3) as a JSON list of
  /// `{"period_start": "YYYY-MM-DD", "amount": <whole pesos>}`.
  late final lastCharges = text().nullable()();

  /// Periods paid ahead the server holds and has not used yet (S6, #7);
  /// null from a server that does not send it.
  late final prepaidPeriods = integer().nullable()();

  /// 'YYYY-MM-DD' up to which the server counts the rental paid (S6, #7);
  /// null without prepaid periods or from a server that does not send it.
  late final paidUntil = text().nullable()();

  /// 'YYYY-MM-DD' of the first charge not covered by prepaid periods (S6,
  /// #7); null from a server that does not send it.
  late final nextDueOn = text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {rentalId};
}
