import 'package:drift/drift.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/services/table_changes.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/history/domain/models/day_activity.dart';
import 'package:app/features/sales/data/database/record_status.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';

/// The summary of each kind of the driver's day the history shows under its
/// filter (S8), read from the records stored on the device: the sales, the
/// visits and the container movements of a day, never the cancelled ones.
class DayActivityRepository {
  DayActivityRepository(this._db);

  final AppDatabase _db;

  /// The sales of [day]'s date that are not cancelled, read again at every
  /// change of the sales.
  Stream<DaySales> watchSales(DateTime day) =>
      watchTables(_db, [_db.saleTable]).asyncMap((_) => _sales(day));

  Future<DaySales> _sales(DateTime day) async {
    final (start, end) = _bounds(day);
    final rows =
        await (_db.select(_db.saleTable)..where(
              (t) =>
                  _notCancelledSale(t) &
                  t.saleDate.isBiggerOrEqualValue(start) &
                  t.saleDate.isSmallerThanValue(end),
            ))
            .get();
    var total = 0;
    var collected = 0;
    var owed = 0;
    for (final row in rows) {
      final sale = _toSale(row);
      final paid = sale.settlement.total;
      total += sale.total;
      collected += paid;
      if (sale.amountDue > paid) owed += sale.amountDue - paid;
    }
    return DaySales(
      count: rows.length,
      total: total,
      collected: collected,
      owed: owed,
    );
  }

  /// The visits that arrived on [day]'s date and how many of them hold a
  /// sale that is not cancelled, read again at every change of the visits
  /// or the sales.
  Stream<DayVisits> watchVisits(DateTime day) => watchTables(_db, [
    _db.visitTable,
    _db.saleTable,
  ]).asyncMap((_) => _visits(day));

  Future<DayVisits> _visits(DateTime day) async {
    final (start, end) = _bounds(day);
    final v = _db.visitTable;
    final inDay =
        v.arrived_at.isBiggerOrEqualValue(start) &
        v.arrived_at.isSmallerThanValue(end);

    final total = v.visitId.count();
    final all = _db.selectOnly(v)
      ..addColumns([total])
      ..where(inDay);

    final s = _db.saleTable;
    final soldVisits = _db.selectOnly(s)
      ..addColumns([s.visitId])
      ..where(s.visitId.isNotNull() & _notCancelledSale(s));
    final withSale = v.visitId.count();
    final sold = _db.selectOnly(v)
      ..addColumns([withSale])
      ..where(inDay & v.visitId.isInQuery(soldVisits));

    return DayVisits(
      total: (await all.getSingle()).read(total) ?? 0,
      withSale: (await sold.getSingle()).read(withSale) ?? 0,
    );
  }

  /// The containers delivered and returned on [day]'s date per container
  /// type, one per type that moved, ordered by code and labelled with it;
  /// read again at every change of the movements, the sales or the rental
  /// deliveries.
  ///
  /// A reversal only undoes another movement, so neither counts; nor does
  /// the movement of a cancelled sale or rental delivery.
  Stream<List<DayContainerFlow>> watchContainerFlows(DateTime day) =>
      watchTables(_db, [
        _db.containerMovementTable,
        _db.saleTable,
        _db.rentalDeliveryTable,
      ]).asyncMap((_) => _containerFlows(day));

  Future<List<DayContainerFlow>> _containerFlows(DateTime day) async {
    final (start, end) = _bounds(day);
    final m = _db.containerMovementTable;
    final sales = _db.saleTable;
    final deliveries = _db.rentalDeliveryTable;

    final reversed = _db.selectOnly(m)
      ..addColumns([m.reversesMovementId])
      ..where(m.reversesMovementId.isNotNull());

    final query =
        _db.select(m).join([
          leftOuterJoin(sales, sales.saleId.equalsExp(m.saleId)),
          leftOuterJoin(
            deliveries,
            deliveries.rentalDeliveryId.equalsExp(m.rentalDeliveryId),
          ),
        ])..where(
          m.reversesMovementId.isNull() &
              m.containerMovementId.isNotInQuery(reversed) &
              m.createdAt.isBiggerOrEqualValue(start) &
              m.createdAt.isSmallerThanValue(end),
        );

    final delivered = <String, int>{};
    final returned = <String, int>{};
    for (final row in await query.get()) {
      final sale = row.readTableOrNull(sales);
      if (sale != null &&
          (sale.status == RecordStatus.cancelled || sale.cancelledAt != null)) {
        continue;
      }
      if (row.readTableOrNull(deliveries)?.cancelledAt != null) continue;
      final movement = row.readTable(m);
      final code = movement.containerType;
      delivered[code] = (delivered[code] ?? 0) + movement.deliveredQuantity;
      returned[code] = (returned[code] ?? 0) + movement.returnedQuantity;
    }

    final codes = delivered.keys.toList()..sort();
    return [
      for (final code in codes)
        if (delivered[code] != 0 || returned[code] != 0)
          DayContainerFlow(
            code: code,
            label: code,
            delivered: delivered[code]!,
            returned: returned[code]!,
          ),
    ];
  }

  /// A sale counts unless it is cancelled, as the day's cash reads its
  /// payments.
  static Expression<bool> _notCancelledSale($SaleTableTable t) =>
      t.status.isNotValue(RecordStatus.cancelled) & t.cancelledAt.isNull();

  static (DateTime, DateTime) _bounds(DateTime day) => (
    DateTime(day.year, day.month, day.day),
    DateTime(day.year, day.month, day.day + 1),
  );

  /// The sale of [row] with only what [Sale.settlement] needs, so the day
  /// splits each one exactly as the sale itself collected it.
  static Sale _toSale(SaleTableData row) => Sale(
    id: row.saleId,
    customer: Customer(
      id: row.customerId,
      name: '',
      addresses: const [],
      preferences: const [],
    ),
    items: const [],
    total: row.totalAmount,
    paymentMethod: PaymentMethod.values.firstWhere(
      (m) => m.name == row.paymentMethod,
      orElse: () => PaymentMethod.cash,
    ),
    date: row.saleDate,
    cashAmount: row.cashAmount,
    transferAmount: row.transferAmount,
    creditApplied: row.creditApplied,
  );
}
