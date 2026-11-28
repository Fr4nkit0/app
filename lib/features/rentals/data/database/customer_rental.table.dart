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

  @override
  Set<Column<Object>> get primaryKey => {rentalId};
}
