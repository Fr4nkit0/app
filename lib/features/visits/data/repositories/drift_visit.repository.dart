import 'package:drift/drift.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/sales/data/database/record_status.dart';
import 'package:app/features/sync/pull/pull_applier.dart' show dateOnly;
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/visits/data/repositories/visit.repository.dart';
import 'package:app/features/visits/domain/models/visit.dart';
import 'package:app/features/visits/domain/models/visit_outcome.dart';
import 'package:app/features/visits/domain/models/visit_type.dart';

class DriftVisitRepository implements VisitRepository {
  DriftVisitRepository(AppDatabase db)
    : _db = db,
      _queue = DriftPendingChangeRepository(db);

  final AppDatabase _db;
  final PendingChangeRepository _queue;

  @override
  Future<void> recordVisit(Visit v) async {
    await _db
        .into(_db.visitTable)
        .insert(
          VisitTableCompanion.insert(
            visitId: Value(v.visitId),
            routeStopId: v.routeStopId,
            customerId: v.customerId,
            visitType: v.visitType.name,
            outcomeId: Value(v.outcomeId),
            arrived_at: v.arrivedAt,
            observations: Value(v.observations),
            amountCollected: Value(v.amountCollected),
          ),
        );

    await _queue.enqueue(
      entity: PendingEntity.visit,
      entityId: v.visitId,
      action: PendingAction.insert,
      payload: {
        'visitId': v.visitId,
        'routeStopId': v.routeStopId,
        'customerId': v.customerId,
        'visitType': v.visitType.name,
        'outcomeId': v.outcomeId,
        'arrivedAt': v.arrivedAt.toIso8601String(),
        'observations': v.observations,
        'amountCollected': v.amountCollected,
      },
    );
  }

  @override
  Stream<List<Visit>> watchVisitsForStop(String routeStopId) {
    return (_db.select(_db.visitTable)
          ..where((t) => t.routeStopId.equals(routeStopId))
          ..orderBy([(t) => OrderingTerm.desc(t.arrived_at)]))
        .watch()
        .map((rows) => rows.map(_rowToVisit).toList());
  }

  @override
  Stream<List<VisitOutcome>> watchOutcomes() {
    return (_db.select(_db.visitOutcomeTable)
          ..where((t) => t.enabled.equals(true))
          ..orderBy([(t) => OrderingTerm.asc(t.id)]))
        .watch()
        .map(
          (rows) => [
            for (final r in rows)
              VisitOutcome(
                id: r.id,
                code: r.code,
                name: r.name,
                triggersReschedule: r.triggersReschedule,
              ),
          ],
        );
  }

  @override
  Future<Visit?> findVisit(String visitId) async {
    final row = await (_db.select(
      _db.visitTable,
    )..where((t) => t.visitId.equals(visitId))).getSingleOrNull();
    return row == null ? null : _rowToVisit(row);
  }

  @override
  Future<VisitOutcome?> findOutcome(int id) async {
    final row = await (_db.select(
      _db.visitOutcomeTable,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null
        ? null
        : VisitOutcome(
            id: row.id,
            code: row.code,
            name: row.name,
            triggersReschedule: row.triggersReschedule,
          );
  }

  @override
  Future<bool> stopHasSales(String routeStopId) async {
    final sale =
        await (_db.select(_db.saleTable)
              ..where(
                (t) =>
                    t.visitId.equals(routeStopId) &
                    t.status.equals(RecordStatus.confirmed),
              )
              ..limit(1))
            .getSingleOrNull();
    return sale != null;
  }

  @override
  Future<String?> todayVisitIdFor(
    String customerId, {
    required DateTime today,
  }) async {
    final open = await _openVisitStopOf(customerId, today: today);
    if (open != null) return open;
    final rows =
        await (_db.select(_db.visitTable).join([
                innerJoin(
                  _db.routeStopTable,
                  _db.routeStopTable.routeStopId.equalsExp(
                    _db.visitTable.routeStopId,
                  ),
                ),
                innerJoin(
                  _db.routeTable,
                  _db.routeTable.routeId.equalsExp(_db.routeStopTable.routeId),
                ),
              ])
              ..where(
                _db.visitTable.customerId.equals(customerId) &
                    _db.routeTable.route_date.equals(dateOnly(today)),
              )
              ..orderBy([OrderingTerm.desc(_db.visitTable.arrived_at)])
              ..limit(1))
            .get();
    return rows.isEmpty
        ? null
        : rows.first.readTable(_db.visitTable).routeStopId;
  }

  /// The stop of [customerId] on [today]'s route whose visit is in
  /// progress: still pending, with no visit recorded (it is recorded when
  /// the visit closes) and something already recorded in it (a sale, a
  /// payment, a rental delivery, a container movement, a balance correction
  /// or a rental quantity change carrying the stop's id). The latest
  /// activity wins when there are several; null when there is none.
  Future<String?> _openVisitStopOf(
    String customerId, {
    required DateTime today,
  }) async {
    final rows = await _db
        .customSelect(
          'WITH activity(stop_id, at) AS ('
          'SELECT visit_id, created_at FROM sales '
          'UNION ALL SELECT visit_id, created_at FROM payments '
          'UNION ALL SELECT visit_id, created_at FROM rental_deliveries '
          'UNION ALL SELECT visit_id, created_at FROM container_movements '
          'UNION ALL SELECT visit_id, created_at FROM balance_corrections '
          'UNION ALL SELECT visit_id, created_at '
          'FROM customer_rental_quantity_changes) '
          'SELECT s.route_stop_id AS id, MAX(a.at) AS last_at '
          'FROM route_stops s '
          'JOIN routes r ON r.route_id = s.route_id '
          'JOIN activity a ON a.stop_id = s.route_stop_id '
          "WHERE s.customer_id = ?1 AND s.status = 'pending' "
          'AND r.route_date = ?2 AND NOT EXISTS '
          '(SELECT 1 FROM visits v WHERE v.route_stop_id = s.route_stop_id) '
          'GROUP BY s.route_stop_id ORDER BY last_at DESC LIMIT 1',
          variables: [
            Variable.withString(customerId),
            Variable.withString(dateOnly(today)),
          ],
          readsFrom: {
            _db.routeStopTable,
            _db.routeTable,
            _db.visitTable,
            _db.saleTable,
            _db.paymentTable,
            _db.rentalDeliveryTable,
            _db.containerMovementTable,
            _db.balanceCorrectionTable,
            _db.customerRentalQuantityChangeTable,
          },
        )
        .get();
    return rows.isEmpty ? null : rows.first.read<String>('id');
  }

  @override
  Future<void> editVisit(
    String visitId, {
    required int outcomeId,
    String? observations,
    required DateTime modifiedAt,
  }) async {
    await (_db.update(
      _db.visitTable,
    )..where((t) => t.visitId.equals(visitId))).write(
      VisitTableCompanion(
        outcomeId: Value(outcomeId),
        observations: Value(observations),
        lastModifiedDate: Value(modifiedAt),
      ),
    );

    // The push rebuilds the visit from its row and sends it as an edit.
    await _queue.enqueue(
      entity: PendingEntity.visit,
      entityId: visitId,
      action: PendingAction.update,
      payload: {
        'visitId': visitId,
        'outcomeId': outcomeId,
        'observations': observations,
        'modifiedAt': modifiedAt.toIso8601String(),
      },
    );
  }

  @override
  Future<Visit?> latestVisitForStop(String routeStopId) async {
    final row =
        await (_db.select(_db.visitTable)
              ..where((t) => t.routeStopId.equals(routeStopId))
              ..orderBy([(t) => OrderingTerm.desc(t.arrived_at)])
              ..limit(1))
            .getSingleOrNull();
    return row == null ? null : _rowToVisit(row);
  }

  @override
  Future<void> markVisitDelivered(
    String visitId, {
    String? observations,
    required DateTime modifiedAt,
  }) async {
    await (_db.update(
      _db.visitTable,
    )..where((t) => t.visitId.equals(visitId))).write(
      VisitTableCompanion(
        outcomeId: const Value(null),
        visitType: Value(VisitType.sale.name),
        observations: Value(observations),
        lastModifiedDate: Value(modifiedAt),
      ),
    );

    // Like an edit: the push rebuilds the visit from its row and sends it
    // with modified_at, ahead of the records of the same operation.
    await _queue.enqueue(
      entity: PendingEntity.visit,
      entityId: visitId,
      action: PendingAction.update,
      payload: {
        'visitId': visitId,
        'outcomeId': null,
        'observations': observations,
        'modifiedAt': modifiedAt.toIso8601String(),
      },
    );
  }

  Visit _rowToVisit(VisitTableData row) => Visit(
    visitId: row.visitId,
    routeStopId: row.routeStopId,
    customerId: row.customerId,
    visitType: VisitType.values.firstWhere(
      (e) => e.name == row.visitType,
      orElse: () => VisitType.visit,
    ),
    outcomeId: row.outcomeId,
    arrivedAt: row.arrived_at,
    observations: row.observations,
    amountCollected: row.amountCollected,
  );
}
