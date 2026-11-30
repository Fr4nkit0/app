import 'package:drift/drift.dart';
import 'package:app/core/services/database_mixins.dart';
import 'package:app/features/customers/data/database/customer.table.dart';
import 'package:app/features/products/data/database/product.table.dart';

/// Units delivered to a customer fully paid with their units in favor (S1):
/// no sale, no payment and no account entry; it takes the units in favor
/// and the truck stock.
class RentalDeliveryTable extends Table with Timestamps {
  @override
  String get tableName => 'rental_deliveries';

  late final rentalDeliveryId = text().clientDefault(() => uuid.v4())();
  late final customerId = text().references(
    CustomerTable,
    #customerId,
    onDelete: KeyAction.restrict,
  )();

  /// The visit (its stop's id) it was made in; null off route.
  late final visitId = text().nullable()();
  late final deliveryDate = dateTime().withDefault(currentDateAndTime)();
  late final notes = text().nullable()();
  late final cancelledAt = dateTime().nullable()();
  late final cancellationReason = text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {rentalDeliveryId};
}

/// One product of a rental delivery and how many units it took.
class RentalDeliveryLineTable extends Table with Timestamps {
  @override
  String get tableName => 'rental_delivery_lines';

  late final rentalDeliveryLineId = text().clientDefault(() => uuid.v4())();
  late final rentalDeliveryId = text().references(
    RentalDeliveryTable,
    #rentalDeliveryId,
    onDelete: KeyAction.cascade,
  )();
  late final productId = text().references(
    ProductTable,
    #productId,
    onDelete: KeyAction.restrict,
  )();
  late final quantity = integer()();

  @override
  Set<Column<Object>> get primaryKey => {rentalDeliveryLineId};
}
