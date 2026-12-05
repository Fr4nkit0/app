import 'package:drift/drift.dart';

import 'package:app/core/services/database_mixins.dart';

/// Money the driver spent during the day (S2, #16), recorded on the device
/// or downloaded (the driver's own after a reinstall, the office's).
///
/// A cancellation lives on the row ([cancelledAt], [cancellationReason]),
/// like a payment's or a sale's: an expense is cancelled at most once, the
/// list and the day total read one table, and the queued cancellation is
/// keyed by the expense's id.
class DriverExpenseTable extends Table with Timestamps {
  @override
  String get tableName => 'driver_expenses';

  late final expenseId = text().clientDefault(() => uuid.v4())();

  /// `CNG`, `OIL`, `FOOD` or `OTHER` (ExpenseCategory wire name).
  late final category = text()();

  /// Whole pesos.
  late final amount = integer()();
  late final note = text().nullable()();
  late final spentAt = dateTime()();

  /// `driver` or `office` (ExpenseOrigin wire name).
  late final origin = text().withDefault(const Constant('driver'))();

  /// Server id of the route the server tied it to, when downloaded.
  late final routeServerId = integer().nullable()();
  late final cancelledAt = dateTime().nullable()();
  late final cancellationReason = text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {expenseId};
}
