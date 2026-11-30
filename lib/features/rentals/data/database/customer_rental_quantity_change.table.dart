import 'package:drift/drift.dart';
import 'package:app/core/services/database_mixins.dart';

/// The driver changed how many dispensers a rental covers (S14, S15): the
/// new fee runs from the next charge, and the dispensers delivered or taken
/// back now travel with the change (`dispensers_moved`), never on their
/// own. [previousQuantity] is what a rejected change goes back to.
class CustomerRentalQuantityChangeTable extends Table with Timestamps {
  @override
  String get tableName => 'customer_rental_quantity_changes';

  /// Also the change's client uuid on the wire.
  late final changeId = text().clientDefault(() => uuid.v4())();

  /// Local id of the rental it changes.
  late final rentalId = text()();
  late final customerId = text()();

  /// Local id of the rental product.
  late final productId = text()();
  late final previousQuantity = integer()();
  late final quantity = integer()();

  /// Dispensers delivered (up) or taken back (down) now, 0..|difference|.
  late final dispensersMoved = integer().withDefault(const Constant(0))();
  late final changedAt = dateTime()();

  /// The visit (its stop's id) the dispensers moved in; null off a visit.
  late final visitId = text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {changeId};
}
