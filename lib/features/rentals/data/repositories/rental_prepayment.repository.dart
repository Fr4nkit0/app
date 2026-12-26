import 'package:drift/drift.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/services/table_changes.dart';
import 'package:app/features/payments/domain/transfer_date.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';

/// Where rental prepayments are stored and queued for push (S6, #7). They
/// never touch the customer's account or balance (D1).
///
/// The writes that queue a change must run inside the use case's unit of
/// work, so the row and its queue entry land together or not at all.
abstract class RentalPrepaymentRepository {
  /// The prepayments of the rental [rentalId], newest first, read again at
  /// every change of the prepayments or of the queue (a push turns them
  /// pushed).
  Stream<List<RentalPrepayment>> watchForRental(String rentalId);

  /// The prepayments recorded on the visit [visitId] (its stop's id),
  /// oldest first, cancelled ones too, read again at every change of the
  /// prepayments or of the queue (field-test-8 S3).
  Stream<List<RentalPrepayment>> watchForVisit(String visitId);

  /// The prepayment [id], or null when it is not on the device.
  Future<RentalPrepayment?> find(String id);

  /// Stores a new prepayment and queues its insert.
  Future<void> insert(RentalPrepayment prepayment);

  /// Removes a not yet pushed prepayment together with its queued changes.
  Future<void> deleteUnsent(String id);

  /// Marks the prepayment cancelled at [at] for [reason] and, unless
  /// [queue] is false (the server already holds the cancellation), queues
  /// it.
  Future<void> cancel(
    String id, {
    required DateTime at,
    required String? reason,
    bool queue = true,
  });
}

class DriftRentalPrepaymentRepository implements RentalPrepaymentRepository {
  DriftRentalPrepaymentRepository(this._db)
    : _queue = DriftPendingChangeRepository(_db);

  final AppDatabase _db;
  final PendingChangeRepository _queue;

  /// Payload key of the customer a queued prepayment belongs to: the
  /// history names it even after a rejection removed the row.
  static const customerIdKey = 'customerId';

  @override
  Stream<List<RentalPrepayment>> watchForRental(String rentalId) => watchTables(
    _db,
    [_db.rentalPrepaymentTable, _db.pendingChangeTable],
  ).asyncMap((_) => _forRental(rentalId));

  Future<List<RentalPrepayment>> _forRental(String rentalId) async {
    final rows =
        await (_db.select(_db.rentalPrepaymentTable)
              ..where((t) => t.rentalId.equals(rentalId))
              ..orderBy([
                (t) => OrderingTerm.desc(t.recordedAt),
                (t) => OrderingTerm.desc(t.createdAt),
                (t) => OrderingTerm.asc(t.prepaymentId),
              ]))
            .get();
    final unsent = await _unsent({for (final r in rows) r.prepaymentId});
    return [for (final r in rows) fromRow(r, unsent: unsent)];
  }

  @override
  Stream<List<RentalPrepayment>> watchForVisit(String visitId) => watchTables(
    _db,
    [_db.rentalPrepaymentTable, _db.pendingChangeTable],
  ).asyncMap((_) => _forVisit(visitId));

  Future<List<RentalPrepayment>> _forVisit(String visitId) async {
    final rows =
        await (_db.select(_db.rentalPrepaymentTable)
              ..where((t) => t.visitId.equals(visitId))
              ..orderBy([
                (t) => OrderingTerm.asc(t.recordedAt),
                (t) => OrderingTerm.asc(t.createdAt),
                (t) => OrderingTerm.asc(t.prepaymentId),
              ]))
            .get();
    final unsent = await _unsent({for (final r in rows) r.prepaymentId});
    return [for (final r in rows) fromRow(r, unsent: unsent)];
  }

  @override
  Future<RentalPrepayment?> find(String id) async {
    final row = await _row(id);
    if (row == null) return null;
    return fromRow(row, unsent: await _unsent({id}));
  }

  @override
  Future<void> insert(RentalPrepayment p) async {
    await _db
        .into(_db.rentalPrepaymentTable)
        .insert(
          RentalPrepaymentTableCompanion.insert(
            prepaymentId: Value(p.id),
            rentalId: p.rentalId,
            customerId: p.customerId,
            periods: p.periods,
            periodFee: p.periodFee,
            amount: p.amount,
            paymentMethod: p.method.wireName,
            cashAmount: Value(p.cashAmount),
            transferAmount: Value(p.transferAmount),
            transferDate: Value(_wireDate(p.transferDate)),
            visitId: Value(p.visitId),
            recordedAt: p.recordedAt,
          ),
        );
    await _queue.enqueue(
      entity: PendingEntity.rentalPrepayment,
      entityId: p.id,
      action: PendingAction.insert,
      payload: {
        customerIdKey: p.customerId,
        'rentalId': p.rentalId,
        'periods': p.periods,
        'amount': p.amount,
        'paymentMethod': p.method.wireName,
        if (p.cashAmount != null) 'cashAmount': p.cashAmount,
        if (p.transferAmount != null) 'transferAmount': p.transferAmount,
      },
    );
  }

  @override
  Future<void> deleteUnsent(String id) async {
    await (_db.delete(_db.pendingChangeTable)..where(
          (t) =>
              t.entity.equals(PendingEntity.rentalPrepayment.wireName) &
              t.entityId.equals(id) &
              t.status.equals(PendingStatus.pending.wireName),
        ))
        .go();
    await (_db.delete(
      _db.rentalPrepaymentTable,
    )..where((t) => t.prepaymentId.equals(id))).go();
  }

  @override
  Future<void> cancel(
    String id, {
    required DateTime at,
    required String? reason,
    bool queue = true,
  }) async {
    final row = await _row(id);
    await (_db.update(
      _db.rentalPrepaymentTable,
    )..where((t) => t.prepaymentId.equals(id))).write(
      RentalPrepaymentTableCompanion(
        cancelledAt: Value(at),
        cancellationReason: Value(reason),
        lastModifiedDate: Value(DateTime.now()),
      ),
    );
    if (!queue) return;
    await _queue.enqueue(
      entity: PendingEntity.rentalPrepaymentCancellation,
      entityId: id,
      action: PendingAction.insert,
      payload: {
        customerIdKey: row?.customerId,
        'reason': reason,
        'cancelledAt': at.toIso8601String(),
      },
    );
  }

  /// Takes back a cancellation the server refused: the prepayment counts
  /// again.
  Future<void> undoCancellation(String id) async {
    await (_db.update(
      _db.rentalPrepaymentTable,
    )..where((t) => t.prepaymentId.equals(id))).write(
      const RentalPrepaymentTableCompanion(
        cancelledAt: Value(null),
        cancellationReason: Value(null),
      ),
    );
  }

  /// Links the prepayment to the id the server assigned it.
  Future<void> linkServerId(String id, int serverId) async {
    await (_db.update(_db.rentalPrepaymentTable)
          ..where((t) => t.prepaymentId.equals(id)))
        .write(RentalPrepaymentTableCompanion(serverId: Value(serverId)));
  }

  /// Takes back a prepayment the server refused: it never reached the
  /// server, so it leaves the device (its queue entry keeps the values and
  /// the reason). One the server already holds is kept.
  Future<void> takeBack(String id) async {
    final row = await _row(id);
    if (row == null || row.serverId != null) return;
    await (_db.delete(
      _db.rentalPrepaymentTable,
    )..where((t) => t.prepaymentId.equals(id))).go();
    await _queue.recordRejection(
      entity: PendingEntity.rentalPrepayment,
      entityId: id,
      refused: {
        'periods': row.periods,
        'amount': row.amount,
        'payment_method': row.paymentMethod,
        if (row.cashAmount != null) 'cash_amount': row.cashAmount,
        if (row.transferAmount != null) 'transfer_amount': row.transferAmount,
      },
      rollback: RejectionRollback.deleted,
    );
  }

  /// Stores [p] as the server holds it (bootstrap or pull), without
  /// queuing anything: inserted, or replacing the row of the same id.
  Future<void> storeFromServer(
    RentalPrepayment p, {
    required int? serverId,
  }) async {
    final cancelled = p.status == RentalPrepaymentStatus.cancelled;
    await _db
        .into(_db.rentalPrepaymentTable)
        .insertOnConflictUpdate(
          RentalPrepaymentTableCompanion.insert(
            prepaymentId: Value(p.id),
            rentalId: p.rentalId,
            customerId: p.customerId,
            periods: p.periods,
            periodFee: p.periodFee,
            amount: p.amount,
            paymentMethod: p.method.wireName,
            cashAmount: Value(p.cashAmount),
            transferAmount: Value(p.transferAmount),
            transferDate: Value(_wireDate(p.transferDate)),
            visitId: Value(p.visitId),
            recordedAt: p.recordedAt,
            consumedPeriods: Value(p.consumedPeriods),
            serverId: Value(serverId),
            cancelledAt: Value(
              cancelled ? p.cancelledAt ?? DateTime.now() : null,
            ),
            cancellationReason: Value(cancelled ? p.cancellationReason : null),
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
                      PendingEntity.rentalPrepayment.wireName,
                      PendingEntity.rentalPrepaymentCancellation.wireName,
                    ]) &
                    t.entityId.equals(id) &
                    t.status.equals(PendingStatus.pending.wireName),
              )
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  Future<RentalPrepaymentTableData?> _row(String id) => (_db.select(
    _db.rentalPrepaymentTable,
  )..where((t) => t.prepaymentId.equals(id))).getSingleOrNull();

  /// Which of [ids] have their own insert still waiting to be pushed.
  Future<Set<String>> _unsent(Set<String> ids) async {
    if (ids.isEmpty) return const {};
    final t = _db.pendingChangeTable;
    final query = _db.selectOnly(t, distinct: true)
      ..addColumns([t.entityId])
      ..where(
        t.entity.equals(PendingEntity.rentalPrepayment.wireName) &
            t.status.equals(PendingStatus.pending.wireName) &
            t.entityId.isIn(ids),
      );
    return {for (final row in await query.get()) row.read(t.entityId)!};
  }

  static String? _wireDate(DateTime? day) =>
      day == null ? null : TransferDate.toWire(day);

  /// The prepayment a stored [row] holds; pushed once it has a server id or
  /// its insert is not among [unsent] (the ids whose insert still waits in
  /// the queue).
  static RentalPrepayment fromRow(
    RentalPrepaymentTableData row, {
    required Set<String> unsent,
  }) => RentalPrepayment(
    id: row.prepaymentId,
    rentalId: row.rentalId,
    customerId: row.customerId,
    periods: row.periods,
    periodFee: row.periodFee,
    amount: row.amount,
    method: RentalPrepaymentMethod.fromWire(row.paymentMethod),
    cashAmount: row.cashAmount,
    transferAmount: row.transferAmount,
    transferDate: TransferDate.fromWire(row.transferDate),
    visitId: row.visitId,
    recordedAt: row.recordedAt,
    status: row.cancelledAt != null
        ? RentalPrepaymentStatus.cancelled
        : RentalPrepaymentStatus.active,
    consumedPeriods: row.consumedPeriods,
    pushed: row.serverId != null || !unsent.contains(row.prepaymentId),
    cancelledAt: row.cancelledAt,
    cancellationReason: row.cancellationReason,
  );
}
