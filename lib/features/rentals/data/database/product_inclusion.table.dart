import 'package:drift/drift.dart';
import 'package:app/core/services/database_mixins.dart';

/// Units of another product a product leaves in the customer's favor when
/// charged (the rental's 4 bidones), as downloaded from the server.
class ProductInclusionTable extends Table with Timestamps {
  @override
  String get tableName => 'product_inclusions';

  late final inclusionId = text().clientDefault(() => uuid.v4())();

  /// Local id of the product that includes the units.
  late final productId = text()();

  /// Local id of the product whose units it includes.
  late final includedProductId = text()();
  late final quantity = integer()();

  @override
  Set<Column<Object>> get primaryKey => {inclusionId};
}
