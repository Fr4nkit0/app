import 'package:drift/drift.dart';

import 'package:app/core/services/database_mixins.dart';
import 'package:app/features/customers/data/database/customer.table.dart';

/// A balance the driver counted and corrected: the money debt of a
/// customer, their custody of one container type, or their units in favor
/// of one product. The local balance
/// moves by `counted - seen_balance`, the same difference the server adds.
class BalanceCorrectionTable extends Table with Timestamps {
  @override
  String get tableName => 'balance_corrections';

  late final correctionId = text().clientDefault(() => uuid.v4())();
  late final customerId = text().references(
    CustomerTable,
    #customerId,
    onDelete: KeyAction.restrict,
  )();
  late final visitId = text().nullable()();

  /// `debt`, `containers` or `units` (BalanceTarget wire name).
  late final target = text()();

  /// Catalog code (container_types.code); only for `containers`.
  late final containerType = text().nullable()();

  /// Local id of the product; only for `units`.
  late final productId = text().nullable()();

  /// The real balance the driver counted: whole pesos for `debt` (positive
  /// means owed), a container count for `containers`, a unit count for
  /// `units` (negative means owed).
  late final counted = integer()();

  /// The local balance shown when the driver corrected it.
  late final seenBalance = integer()();
  late final reason = text()();
  late final correctedAt = dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {correctionId};
}
