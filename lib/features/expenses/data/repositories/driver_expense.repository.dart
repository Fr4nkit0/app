import 'package:drift/drift.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/services/table_changes.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';

/// Where the driver's expenses are stored and queued for push (S2, #16).
///
/// The writes that queue a change must run inside the use case's unit of
/// work, so the row and its queue entry land together or not at all.
abstract class DriverExpenseRepository {
  /// The expenses spent on [day]'s date, oldest first, read again at every
  /// change of the expenses or of the queue (a push turns them confirmed).
  Stream<List<DriverExpense>> watchDay(DateTime day);

  /// The expense [id], or null when it is not on the device.
  Future<DriverExpense?> find(String id);

  /// Stores a new expense of the driver and queues its insert.
  Future<void> insert(DriverExpense expense);

  /// Writes the category, amount and note of a not yet pushed expense and
  /// queues the edit.
  Future<void> update(DriverExpense expense);

  /// Removes a not yet pushed expense together with its queued changes.
  Future<void> deleteUnsent(String id);

  /// Marks the expense cancelled at [at] for [reason] and, unless [queue]
  /// is false (the server already holds the cancellation), queues it.
  Future<void> cancel(
    String id, {
    required DateTime at,
    required String? reason,
    bool queue = true,
  });
}

class DriftDriverExpenseRepository implements DriverExpenseRepository {
  DriftDriverExpenseRepository(this._db)
    : _queue = DriftPendingChangeRepository(_db);

  final AppDatabase _db;
  final PendingChangeRepository _queue;

  @override
  Stream<List<DriverExpense>> watchDay(DateTime day) => watchTables(_db, [
    _db.driverExpenseTable,
    _db.pendingChangeTable,
  ]).asyncMap((_) => _day(day));

  Future<List<DriverExpense>> _day(DateTime day) async {
    final start = DateTime(day.year, day.month, day.day);
    final end = DateTime(day.year, day.month, day.day + 1);
    final rows =
        await (_db.select(_db.driverExpenseTable)
              ..where(
                (t) =>
                    t.spentAt.isBiggerOrEqualValue(start) &
                    t.spentAt.isSmallerThanValue(end),
              )
              ..orderBy([
                (t) => OrderingTerm.asc(t.spentAt),
                (t) => OrderingTerm.asc(t.createdAt),
                (t) => OrderingTerm.asc(t.expenseId),
              ]))
            .get();
    final unsent = await _unsent({for (final r in rows) r.expenseId});
    return [for (final r in rows) _toExpense(r, unsent: unsent)];
  }

  @override
  Future<DriverExpense?> find(String id) async {
    final row = await _row(id);
    if (row == null) return null;
    return _toExpense(row, unsent: await _unsent({id}));
  }

  @override
  Future<void> insert(DriverExpense expense) async {
    await _db
        .into(_db.driverExpenseTable)
        .insert(
          DriverExpenseTableCompanion.insert(
            expenseId: Value(expense.id),
            category: expense.category.wireName,
            amount: expense.amount,
            note: Value(expense.note),
            spentAt: expense.spentAt,
            origin: Value(ExpenseOrigin.driver.wireName),
          ),
        );
    await _queue.enqueue(
      entity: PendingEntity.driverExpense,
      entityId: expense.id,
      action: PendingAction.insert,
      payload: _payload(expense),
    );
  }

  @override
  Future<void> update(DriverExpense expense) async {
    await (_db.update(
      _db.driverExpenseTable,
    )..where((t) => t.expenseId.equals(expense.id))).write(
      DriverExpenseTableCompanion(
        category: Value(expense.category.wireName),
        amount: Value(expense.amount),
        note: Value(expense.note),
        lastModifiedDate: Value(DateTime.now()),
      ),
    );
    await _queue.enqueue(
      entity: PendingEntity.driverExpense,
      entityId: expense.id,
      action: PendingAction.update,
      payload: _payload(expense),
    );
  }

  @override
  Future<void> deleteUnsent(String id) async {
    await (_db.delete(_db.pendingChangeTable)..where(
          (t) =>
              t.entity.equals(PendingEntity.driverExpense.wireName) &
              t.entityId.equals(id) &
              t.status.equals(PendingStatus.pending.wireName),
        ))
        .go();
    await (_db.delete(
      _db.driverExpenseTable,
    )..where((t) => t.expenseId.equals(id))).go();
  }

  @override
  Future<void> cancel(
    String id, {
    required DateTime at,
    required String? reason,
    bool queue = true,
  }) async {
    await (_db.update(
      _db.driverExpenseTable,
    )..where((t) => t.expenseId.equals(id))).write(
      DriverExpenseTableCompanion(
        cancelledAt: Value(at),
        cancellationReason: Value(reason),
        lastModifiedDate: Value(DateTime.now()),
      ),
    );
    if (!queue) return;
    await _queue.enqueue(
      entity: PendingEntity.driverExpenseCancellation,
      entityId: id,
      action: PendingAction.insert,
      payload: {'reason': reason, 'cancelledAt': at.toIso8601String()},
    );
  }

  /// Takes back a cancellation the server refused: the expense counts
  /// again.
  Future<void> undoCancellation(String id) async {
    await (_db.update(
      _db.driverExpenseTable,
    )..where((t) => t.expenseId.equals(id))).write(
      const DriverExpenseTableCompanion(
        cancelledAt: Value(null),
        cancellationReason: Value(null),
      ),
    );
  }

  /// Links the expense to the id the server assigned it.
  Future<void> linkServerId(String id, int serverId) async {
    await (_db.update(_db.driverExpenseTable)
          ..where((t) => t.expenseId.equals(id)))
        .write(DriverExpenseTableCompanion(serverId: Value(serverId)));
  }

  /// Takes back an expense the server refused: it never reached the
  /// server, so it leaves the device (its queue entry keeps the values and
  /// the reason). One the server already holds is kept.
  Future<void> takeBack(String id) async {
    final row = await _row(id);
    if (row == null || row.serverId != null) return;
    await (_db.delete(
      _db.driverExpenseTable,
    )..where((t) => t.expenseId.equals(id))).go();
    await _queue.recordRejection(
      entity: PendingEntity.driverExpense,
      entityId: id,
      refused: {
        'category': row.category,
        'amount': row.amount,
        'note': row.note,
      },
      rollback: RejectionRollback.deleted,
    );
  }

  /// Stores [expense] as the server holds it (bootstrap or pull), without
  /// queuing anything: inserted, or replacing the row of the same id.
  Future<void> storeFromServer(
    DriverExpense expense, {
    required int? serverId,
    int? routeServerId,
  }) async {
    final cancelled = expense.status == DriverExpenseStatus.cancelled;
    await _db
        .into(_db.driverExpenseTable)
        .insertOnConflictUpdate(
          DriverExpenseTableCompanion.insert(
            expenseId: Value(expense.id),
            category: expense.category.wireName,
            amount: expense.amount,
            note: Value(expense.note),
            spentAt: expense.spentAt,
            origin: Value(expense.origin.wireName),
            routeServerId: Value(routeServerId),
            serverId: Value(serverId),
            cancelledAt: Value(
              cancelled ? expense.cancelledAt ?? DateTime.now() : null,
            ),
            cancellationReason: Value(
              cancelled ? expense.cancellationReason : null,
            ),
          ),
        );
  }

  /// Whether [id] has a change still waiting to be pushed (its own or its
  /// cancellation's): the server copy must not overwrite it.
  Future<bool> hasUnsent(String id) async {
    final row =
        await (_db.select(_db.pendingChangeTable)
              ..where(
                (t) =>
                    t.entity.isIn([
                      PendingEntity.driverExpense.wireName,
                      PendingEntity.driverExpenseCancellation.wireName,
                    ]) &
                    t.entityId.equals(id) &
                    t.status.equals(PendingStatus.pending.wireName),
              )
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  Future<DriverExpenseTableData?> _row(String id) => (_db.select(
    _db.driverExpenseTable,
  )..where((t) => t.expenseId.equals(id))).getSingleOrNull();

  /// Which of [ids] have their own change still waiting to be pushed.
  Future<Set<String>> _unsent(Set<String> ids) async {
    if (ids.isEmpty) return const {};
    final t = _db.pendingChangeTable;
    final query = _db.selectOnly(t, distinct: true)
      ..addColumns([t.entityId])
      ..where(
        t.entity.equals(PendingEntity.driverExpense.wireName) &
            t.status.equals(PendingStatus.pending.wireName) &
            t.entityId.isIn(ids),
      );
    return {for (final row in await query.get()) row.read(t.entityId)!};
  }

  static Map<String, dynamic> _payload(DriverExpense e) => {
    'category': e.category.wireName,
    'amount': e.amount,
    'note': e.note,
    'spentAt': e.spentAt.toIso8601String(),
  };

  /// Not pushed while it is the driver's, has no server id and a change of
  /// its own waits in the queue.
  static DriverExpense _toExpense(
    DriverExpenseTableData row, {
    required Set<String> unsent,
  }) {
    final origin = ExpenseOrigin.fromWire(row.origin);
    final status = row.cancelledAt != null
        ? DriverExpenseStatus.cancelled
        : origin == ExpenseOrigin.driver &&
              row.serverId == null &&
              unsent.contains(row.expenseId)
        ? DriverExpenseStatus.pending
        : DriverExpenseStatus.confirmed;
    return DriverExpense(
      id: row.expenseId,
      category: ExpenseCategory.fromWire(row.category),
      amount: row.amount,
      note: row.note,
      spentAt: row.spentAt,
      origin: origin,
      status: status,
      cancelledAt: row.cancelledAt,
      cancellationReason: row.cancellationReason,
    );
  }
}
