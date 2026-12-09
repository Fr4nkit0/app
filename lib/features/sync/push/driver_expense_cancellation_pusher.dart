import '../../../core/services/database.helper.dart';
import '../../expenses/data/repositories/driver_expense.repository.dart';
import '../domain/models/pending_change.dart';
import 'entity_pusher.dart';
import 'sale_cancellation_pusher.dart' show cancellationUuid;

/// Cancellations of pushed driver expenses (S2, #16), referenced by the
/// expense's client uuid (`driver_expense_uuid`).
class DriverExpenseCancellationPusher implements EntityPusher, RejectionAware {
  DriverExpenseCancellationPusher(this._db)
    : _expenses = DriftDriverExpenseRepository(_db);

  static const missing = 'El gasto anulado ya no existe en el dispositivo.';

  final AppDatabase _db;
  final DriftDriverExpenseRepository _expenses;

  @override
  PendingEntity get entity => PendingEntity.driverExpenseCancellation;

  @override
  String get wireKey => 'driver_expense_cancellations';

  @override
  Future<PushPlan> plan(List<PendingChange> changes) async {
    final idsByExpense = <String, List<int>>{};
    for (final c in changes) {
      idsByExpense.putIfAbsent(c.entityId, () => []).add(c.id);
    }

    final records = <PushRecord>[];
    final rejections = <LocalRejection>[];
    for (final MapEntry(key: expenseId, value: ids) in idsByExpense.entries) {
      final row = await (_db.select(
        _db.driverExpenseTable,
      )..where((t) => t.expenseId.equals(expenseId))).getSingleOrNull();
      if (row == null || row.cancelledAt == null) {
        rejections.add(LocalRejection(ids, missing));
        continue;
      }
      final uuid = cancellationUuid('driver_expense', expenseId, ids.first);
      records.add(
        PushRecord(
          uuid: uuid,
          localId: expenseId,
          changeIds: ids,
          body: {
            'uuid': uuid,
            'driver_expense_uuid': expenseId,
            'cancelled_at': row.cancelledAt!.toUtc().toIso8601String(),
            'reason': row.cancellationReason,
          },
        ),
      );
    }
    return PushPlan(records: records, rejections: rejections);
  }

  /// The server answers the expense's own id, which it already has.
  @override
  Future<void> applyAccepted(PushRecord record, int serverId) async {}

  @override
  Future<void> applyRejected(String localId, {Json? current}) =>
      _expenses.undoCancellation(localId);
}
