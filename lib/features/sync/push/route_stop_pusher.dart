import 'package:drift/drift.dart';

import '../../../core/services/database.helper.dart';
import '../domain/models/pending_change.dart';
import 'entity_pusher.dart';
import 'references.dart';

/// Stops the app creates: reschedules later the same day (ADR 0002) and
/// the stop of today of a customer signed up from the route (field-test-4
/// S7, L10, ADR 0005). The two shapes never mix: a new customer's stop
/// carries no `rescheduled_from_*`.
///
/// The server owns stops, so a status change of an existing stop is not
/// sent: the server derives it from the stop's visit (and marks the original
/// of a reschedule as rescheduled), so those changes settle on their own.
///
/// A rejected new customer's stop with nothing recorded in it leaves the
/// route on the device (T8 A1); a rejected reschedule stays as it is.
class RouteStopPusher implements EntityPusher, RejectionAware {
  RouteStopPusher(this._db);

  static const deletedLocally = 'La parada ya no existe en el dispositivo.';
  static const routeNotOnServer = 'La ruta todavía no está en el servidor.';
  static const noTime = 'La parada no tiene horario.';

  final AppDatabase _db;

  @override
  PendingEntity get entity => PendingEntity.routeStop;

  @override
  String get wireKey => 'route_stops';

  @override
  Future<PushPlan> plan(List<PendingChange> changes) async {
    final byStop = <String, List<PendingChange>>{};
    for (final c in changes) {
      byStop.putIfAbsent(c.entityId, () => []).add(c);
    }

    final records = <PushRecord>[];
    final rejections = <LocalRejection>[];
    final settled = <int>[];
    for (final MapEntry(key: stopId, value: stopChanges) in byStop.entries) {
      final ids = [for (final c in stopChanges) c.id];
      final created = stopChanges.any((c) => c.action == PendingAction.insert);
      if (!created) {
        settled.addAll(ids);
        continue;
      }
      final stop = await _stop(stopId);
      if (stop == null) {
        rejections.add(LocalRejection(ids, deletedLocally));
        continue;
      }
      final time = stop.scheduledTime;
      final fromId = stop.rescheduledFromStopId;
      // Only a same-day reschedule may go without a time (field-test-6 L4):
      // the server puts it right after its original. A new customer's stop
      // still needs one.
      if (time == null && fromId == null) {
        rejections.add(LocalRejection(ids, noTime));
        continue;
      }
      final Json shape;
      if (fromId != null) {
        final from = await _stop(fromId);
        shape = reference(
          'rescheduled_from',
          serverId: from?.serverId,
          uuid: fromId,
        );
      } else {
        final route = await (_db.select(
          _db.routeTable,
        )..where((t) => t.routeId.equals(stop.routeId))).getSingleOrNull();
        final routeServerId = route?.serverId;
        if (routeServerId == null) {
          rejections.add(LocalRejection(ids, routeNotOnServer));
          continue;
        }
        shape = {
          'route_id': routeServerId,
          ...await customerReference(_db, stop.customerId),
        };
      }
      records.add(
        PushRecord(
          uuid: stopId,
          changeIds: ids,
          body: {
            'uuid': stopId,
            ...shape,
            // The server takes HH:mm, or null for a reschedule without one.
            'scheduled_time': time?.substring(0, 5),
          },
        ),
      );
    }
    return PushPlan(records: records, rejections: rejections, settled: settled);
  }

  @override
  Future<void> applyAccepted(PushRecord record, int serverId) async {
    await (_db.update(_db.routeStopTable)
          ..where((t) => t.routeStopId.equals(record.uuid)))
        .write(RouteStopTableCompanion(serverId: Value(serverId)));
  }

  /// A new customer's stop the server will not take is disabled, so it
  /// leaves today's route and later route orders do not list it, unless
  /// its visit was recorded or something was recorded in it: that stays
  /// for the driver to see. The rejection itself stays visible with the
  /// other rejected records.
  @override
  Future<void> applyRejected(String localId, {Json? current}) async {
    final stop = await _stop(localId);
    if (stop == null || stop.rescheduledFromStopId != null) return;
    if (await _hasVisitRecords(localId)) return;
    await (_db.update(_db.routeStopTable)
          ..where((t) => t.routeStopId.equals(localId)))
        .write(const RouteStopTableCompanion(enabled: Value(false)));
  }

  /// Whether [stopId] has a visit, or a record of the visit screen linked
  /// to the stop (records of an open visit carry its id) or to its visit.
  Future<bool> _hasVisitRecords(String stopId) async {
    final row = await _db
        .customSelect(
          'WITH links(id) AS (SELECT ?1 UNION ALL '
          'SELECT visit_id FROM visits WHERE route_stop_id = ?1) '
          'SELECT EXISTS (SELECT 1 FROM visits WHERE route_stop_id = ?1) '
          'OR EXISTS (SELECT 1 FROM sales WHERE visit_id IN links) '
          'OR EXISTS (SELECT 1 FROM payments WHERE visit_id IN links) '
          'OR EXISTS (SELECT 1 FROM container_movements '
          'WHERE visit_id IN links) '
          'OR EXISTS (SELECT 1 FROM rental_deliveries WHERE visit_id IN links) '
          'OR EXISTS (SELECT 1 FROM balance_corrections '
          'WHERE visit_id IN links) '
          'OR EXISTS (SELECT 1 FROM customer_rental_quantity_changes '
          'WHERE visit_id IN links) AS recorded',
          variables: [Variable.withString(stopId)],
        )
        .getSingle();
    return row.read<bool>('recorded');
  }

  Future<RouteStopTableData?> _stop(String id) => (_db.select(
    _db.routeStopTable,
  )..where((t) => t.routeStopId.equals(id))).getSingleOrNull();
}
