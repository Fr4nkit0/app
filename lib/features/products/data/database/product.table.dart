import 'package:drift/drift.dart';
import 'package:app/core/services/database_mixins.dart';

class ProductTable extends Table with Timestamps {
  @override
  String get tableName => 'products';

  late final productId = text().clientDefault(() => uuid.v4())();
  late final name = text()();
  late final description = text().nullable()();

  /// Whole pesos.
  late final price = integer()();
  late final stock = integer().withDefault(const Constant(0))();

  /// Server id of the product's container type (catalog `container_types`);
  /// null when the product has none or the server did not send it.
  late final containerTypeId = integer().nullable()();

  /// A rental charge (the monthly subscription): no truck stock, and the
  /// app does not sell it (S12).
  late final isRental = boolean().withDefault(const Constant(false))();
  // late final created_at = dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column<Object>> get primaryKey => {productId};
}
