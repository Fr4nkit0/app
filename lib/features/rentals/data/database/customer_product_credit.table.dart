import 'package:drift/drift.dart';
import 'package:app/core/services/database_mixins.dart';

/// The units of a product a customer holds in their favor: the server's
/// balance minus the prepaid units of the sales it has not received yet. It
/// may go below zero.
class CustomerProductCreditTable extends Table with Timestamps {
  @override
  String get tableName => 'customer_product_credits';

  late final customerId = text()();

  /// Local id of the product.
  late final productId = text()();
  late final balance = integer().withDefault(const Constant(0))();

  /// Server id of the last movement the server counted.
  late final lastMovementId = integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {customerId, productId};
}
