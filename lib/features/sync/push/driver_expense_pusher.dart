import '../../../core/services/database.helper.dart';
import '../../expenses/data/repositories/driver_expense.repository.dart';
import '../domain/models/pending_change.dart';
import 'entity_pusher.dart';

/// Driver expenses (S2, #16): one record per expense with its current
/// values, however many times it was edited before the push. The server
/// derives the driver, the day and the route, and is idempotent by uuid.
class DriverExpensePusher implements EntityPusher, RejectionAware {
  DriverExpensePusher(this._db) : _expenses = DriftDriverExpenseRepository(_db);

  static const missing = 'El gasto ya no existe en el dispositivo.';

  final AppDatabase _db;
  final DriftDriverExpenseRepository _expenses;

  @override
  PendingEntity get entity => PendingEntity.driverExpense;

  @override
  String get wireKey => 'driver_expenses';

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
      if (row == null) {
        rejections.add(LocalRejection(ids, missing));
        continue;
      }
      records.add(
        PushRecord(
          uuid: expenseId,
          changeIds: ids,
          body: {
            'uuid': expenseId,
            'category': row.category,
            'amount': row.amount,
            'note': row.note,
            'spent_at': row.spentAt.toUtc().toIso8601String(),
          },
        ),
      );
    }
    return PushPlan(records: records, rejections: rejections);
  }

  @override
  Future<void> applyAccepted(PushRecord record, int serverId) =>
      _expenses.linkServerId(record.localId, serverId);

  @override
  Future<void> applyRejected(String localId, {Json? current}) =>
      _expenses.takeBack(localId);
}
