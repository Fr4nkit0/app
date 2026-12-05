import 'package:drift/drift.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/services/table_changes.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/sales/data/database/record_status.dart';

/// The cash the driver collected (S2, #16), read from the payments stored
/// on the device.
class DayCashRepository {
  DayCashRepository(this._db);

  final AppDatabase _db;

  /// The cash payments of [day]'s date that are not cancelled, in whole
  /// pesos, read again at every change of the payments.
  Stream<int> watchCashCollected(DateTime day) =>
      watchTables(_db, [_db.paymentTable]).asyncMap((_) => _collected(day));

  Future<int> _collected(DateTime day) async {
    final start = DateTime(day.year, day.month, day.day);
    final end = DateTime(day.year, day.month, day.day + 1);
    final t = _db.paymentTable;
    final total = t.amount.sum();
    final query = _db.selectOnly(t)
      ..addColumns([total])
      ..where(
        t.paymentMethod.equals(PaymentType.cash.dbValue) &
            t.status.isNotValue(RecordStatus.cancelled) &
            t.cancelledAt.isNull() &
            t.createdAt.isBiggerOrEqualValue(start) &
            t.createdAt.isSmallerThanValue(end),
      );
    return (await query.getSingle()).read(total) ?? 0;
  }
}
