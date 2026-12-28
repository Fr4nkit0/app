import 'package:drift/drift.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/services/table_changes.dart';
import 'package:app/features/history/domain/models/day_transfer.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/domain/transfer_date.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/sales/data/database/record_status.dart';

/// The cash the driver collected (S2, #16), read from the payments stored
/// on the device, the rentals paid ahead in cash (S6, #7) and the day's
/// transfers (S3).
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

  /// The cash rental prepayments recorded on [day]'s date that are not
  /// cancelled, in whole pesos (S6, #7, D8): a mixed one counts only its
  /// cash part (field test 8, S4). Read again at every change of the
  /// prepayments.
  Stream<int> watchCashRentalPrepayments(DateTime day) => watchTables(_db, [
    _db.rentalPrepaymentTable,
  ]).asyncMap((_) => _prepaid(day));

  Future<int> _prepaid(DateTime day) async {
    final start = DateTime(day.year, day.month, day.day);
    final end = DateTime(day.year, day.month, day.day + 1);
    final t = _db.rentalPrepaymentTable;
    final cashPart = CaseWhenExpression<int>(
      cases: [
        CaseWhen(
          t.paymentMethod.equals(RentalPrepaymentMethod.mixed.wireName),
          then: t.cashAmount,
        ),
      ],
      orElse: t.amount,
    );
    final total = cashPart.sum();
    final query = _db.selectOnly(t)
      ..addColumns([total])
      ..where(
        t.paymentMethod.isIn([
              RentalPrepaymentMethod.cash.wireName,
              RentalPrepaymentMethod.mixed.wireName,
            ]) &
            t.cancelledAt.isNull() &
            t.recordedAt.isBiggerOrEqualValue(start) &
            t.recordedAt.isSmallerThanValue(end),
      );
    return (await query.getSingle()).read(total) ?? 0;
  }

  /// The transfer payments and rental prepayments paid by transfer that
  /// were collected on [day]'s date and are not cancelled (S3), oldest
  /// first; a mixed prepayment lists only its transfer part (field test 8,
  /// S4), read again at every change of either or of the customers.
  Stream<List<DayTransfer>> watchTransfers(DateTime day) => watchTables(_db, [
    _db.paymentTable,
    _db.rentalPrepaymentTable,
    _db.customerTable,
  ]).asyncMap((_) => _transfers(day));

  Future<List<DayTransfer>> _transfers(DateTime day) async {
    final start = DateTime(day.year, day.month, day.day);
    final end = DateTime(day.year, day.month, day.day + 1);
    final customers = _db.customerTable;

    final p = _db.paymentTable;
    final payments =
        _db.select(p).join([
          leftOuterJoin(
            customers,
            customers.customerId.equalsExp(p.customerId),
          ),
        ])..where(
          p.paymentMethod.equals(PaymentType.transfer.dbValue) &
              p.status.isNotValue(RecordStatus.cancelled) &
              p.cancelledAt.isNull() &
              p.createdAt.isBiggerOrEqualValue(start) &
              p.createdAt.isSmallerThanValue(end),
        );

    final r = _db.rentalPrepaymentTable;
    final prepayments =
        _db.select(r).join([
          leftOuterJoin(
            customers,
            customers.customerId.equalsExp(r.customerId),
          ),
        ])..where(
          r.paymentMethod.isIn([
                RentalPrepaymentMethod.transfer.wireName,
                RentalPrepaymentMethod.mixed.wireName,
              ]) &
              r.cancelledAt.isNull() &
              r.recordedAt.isBiggerOrEqualValue(start) &
              r.recordedAt.isSmallerThanValue(end),
        );

    String nameOf(TypedResult row) =>
        row.readTableOrNull(customers)?.name ?? _unknownCustomer;

    final transfers = [
      for (final row in await payments.get())
        DayTransfer(
          customerName: nameOf(row),
          amount: row.readTable(p).amount,
          collectedAt: row.readTable(p).createdAt,
          transferDate: row.readTable(p).transferDate,
        ),
      for (final row in await prepayments.get())
        DayTransfer(
          customerName: nameOf(row),
          amount: _transferPart(row.readTable(r)),
          collectedAt: row.readTable(r).recordedAt,
          transferDate: TransferDate.fromWire(row.readTable(r).transferDate),
        ),
    ]..sort((a, b) => a.collectedAt.compareTo(b.collectedAt));
    return transfers;
  }

  /// What [row] was paid by transfer: all of a transfer, the transfer part
  /// of a mixed one.
  static int _transferPart(RentalPrepaymentTableData row) =>
      RentalPrepaymentMethod.fromWire(row.paymentMethod) ==
          RentalPrepaymentMethod.mixed
      ? row.transferAmount ?? 0
      : row.amount;

  static const _unknownCustomer = 'Cliente';
}
