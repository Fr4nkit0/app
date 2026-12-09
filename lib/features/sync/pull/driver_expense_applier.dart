import 'package:drift/drift.dart';

import '../../../core/services/database.helper.dart';
import '../../expenses/data/repositories/driver_expense.repository.dart';
import '../../expenses/domain/models/driver_expense.dart';
import '../data/repositories/pending_change.repository.dart';
import '../domain/models/pending_change.dart';
import 'pull_applier.dart';

/// The driver's expenses as the server holds them (S2, #16): the
/// bootstrap's `driver_expenses` (today's, cancelled ones included) and
/// the pull's `driver_expenses` (the office's, created or changed) and
/// `driver_expense_cancellations` events. Every key may be absent.
///
/// A row is matched by its client `uuid` or its server `id`. One with a
/// change still waiting to be pushed keeps its local values and only learns
/// its server id. Nothing is queued: the server already holds all of it.
class DriverExpenseApplier implements PullApplier {
  DriverExpenseApplier(this._db, {DateTime Function()? now})
    : _now = now ?? DateTime.now,
      _expenses = DriftDriverExpenseRepository(_db),
      _queue = DriftPendingChangeRepository(_db);

  final AppDatabase _db;
  final DateTime Function() _now;
  final DriftDriverExpenseRepository _expenses;
  final PendingChangeRepository _queue;

  /// Stores the bootstrap's expenses of the day.
  Future<void> storeToday(List<Json> expenses) async {
    for (final row in expenses) {
      await _store(row);
    }
  }

  @override
  Future<void> applyChanges(
    Map<String, List<Json>> rows,
    PullContext context,
  ) async {
    for (final row in rows['driver_expenses'] ?? const <Json>[]) {
      await _store(row);
    }
    for (final event
        in rows['driver_expense_cancellations'] ?? const <Json>[]) {
      await _cancel(event);
    }
  }

  Future<void> _store(Json row) async {
    final serverId = row['id'] as int?;
    final uuid = (row['uuid'] ?? row['client_uuid']) as String?;
    final spentAt = row['spent_at'] as String?;
    if ((serverId == null && uuid == null) || spentAt == null) return;

    final existing = await _local(serverId: serverId, uuid: uuid);
    final id = existing?.expenseId ?? uuid ?? 'server-expense-$serverId';
    if (existing != null && await _expenses.hasUnsent(id)) {
      if (serverId != null) await _expenses.linkServerId(id, serverId);
      return;
    }

    final cancelledAt = _date(row['cancelled_at']);
    final cancelled = row['status'] == 'CANCELLED' || cancelledAt != null;
    final note = row['note'] as String?;
    await _expenses.storeFromServer(
      DriverExpense(
        id: id,
        category: ExpenseCategory.fromWire(row['category'] as String?),
        amount: toPesos(row['amount']),
        note: note == null || note.trim().isEmpty ? null : note,
        spentAt: DateTime.parse(spentAt).toLocal(),
        // An older server omits the origin: the expense is the driver's
        // unless the row says otherwise.
        origin: row.containsKey('origin')
            ? ExpenseOrigin.fromWire(row['origin'])
            : existing == null
            ? ExpenseOrigin.driver
            : ExpenseOrigin.fromWire(existing.origin),
        status: cancelled
            ? DriverExpenseStatus.cancelled
            : DriverExpenseStatus.confirmed,
        cancelledAt: cancelled ? cancelledAt ?? _now() : null,
        cancellationReason: cancelled
            ? (row['cancellation_reason'] ?? row['reason']) as String? ??
                  existing?.cancellationReason
            : null,
      ),
      serverId: serverId ?? existing?.serverId,
      routeServerId: row['route_id'] as int?,
    );
  }

  /// A cancellation of an expense on the device that is not cancelled yet
  /// is applied; one already cancelled keeps its own. A queued cancellation
  /// of it is settled, since the server already holds it.
  Future<void> _cancel(Json event) async {
    final local = await _local(
      serverId: event['driver_expense_id'] as int?,
      uuid: (event['driver_expense_uuid'] ?? event['client_uuid']) as String?,
    );
    if (local == null) return;
    if (local.cancelledAt == null) {
      await _expenses.cancel(
        local.expenseId,
        at: _date(event['cancelled_at']) ?? _now(),
        reason: event['reason'] as String?,
        queue: false,
      );
    }
    final queued = [
      for (final change in await _queue.getPending())
        if (change.entity == PendingEntity.driverExpenseCancellation &&
            change.entityId == local.expenseId)
          change.id,
    ];
    await _queue.markSent(queued);
  }

  Future<DriverExpenseTableData?> _local({int? serverId, String? uuid}) async {
    if (serverId == null && uuid == null) return null;
    return (_db.select(_db.driverExpenseTable)
          ..where(
            (t) =>
                (serverId == null
                    ? const Constant(false)
                    : t.serverId.equals(serverId)) |
                (uuid == null
                    ? const Constant(false)
                    : t.expenseId.equals(uuid)),
          )
          ..limit(1))
        .getSingleOrNull();
  }

  static DateTime? _date(Object? value) =>
      value is String ? DateTime.parse(value).toLocal() : null;
}
