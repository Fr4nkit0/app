import 'package:drift/drift.dart';

import '../../../core/services/database.helper.dart';
import '../domain/models/pending_change.dart';
import '../pull/pull_applier.dart' show dateOnly;
import 'entity_pusher.dart';
import 'references.dart';

/// Visits the driver rescheduled to another day. The device holds no future
/// route, so the server keeps the visit and adds its stop to the customer's
/// owner route of that day (reusing a stop the customer already has there).
class ScheduledVisitPusher implements EntityPusher, RejectionAware {
  ScheduledVisitPusher(this._db);

  static const deletedLocally =
      'La visita reprogramada ya no existe en el dispositivo.';

  final AppDatabase _db;

  @override
  PendingEntity get entity => PendingEntity.scheduledVisit;

  @override
  String get wireKey => 'scheduled_visits';

  @override
  Future<PushPlan> plan(List<PendingChange> changes) async {
    final byVisit = <String, List<PendingChange>>{};
    for (final c in changes) {
      byVisit.putIfAbsent(c.entityId, () => []).add(c);
    }

    final records = <PushRecord>[];
    final rejections = <LocalRejection>[];
    for (final MapEntry(key: visitId, value: visitChanges) in byVisit.entries) {
      final ids = [for (final c in visitChanges) c.id];
      final visit = await (_db.select(
        _db.scheduledVisitTable,
      )..where((t) => t.scheduledVisitId.equals(visitId))).getSingleOrNull();
      if (visit == null) {
        rejections.add(LocalRejection(ids, deletedLocally));
        continue;
      }
      final from =
          await (_db.select(_db.routeStopTable)..where(
                (t) => t.routeStopId.equals(visit.rescheduledFromStopId),
              ))
              .getSingleOrNull();
      final time = visit.scheduledTime;
      records.add(
        PushRecord(
          uuid: visitId,
          changeIds: ids,
          body: {
            'uuid': visitId,
            ...reference(
              'rescheduled_from',
              serverId: from?.serverId,
              uuid: visit.rescheduledFromStopId,
            ),
            'date': dateOnly(visit.date),
            // The server takes HH:mm.
            if (time != null) 'scheduled_time': time.substring(0, 5),
          },
        ),
      );
    }
    return PushPlan(records: records, rejections: rejections, settled: []);
  }

  @override
  Future<void> applyAccepted(PushRecord record, int serverId) async {
    await (_db.update(_db.scheduledVisitTable)
          ..where((t) => t.scheduledVisitId.equals(record.uuid)))
        .write(ScheduledVisitTableCompanion(serverId: Value(serverId)));
  }

  /// The visit will not happen on that day: it stops showing on the origin
  /// stop, which ends as a visit without anyone home.
  @override
  Future<void> applyRejected(String localId, {Json? current}) async {
    final visit = await (_db.select(
      _db.scheduledVisitTable,
    )..where((t) => t.scheduledVisitId.equals(localId))).getSingleOrNull();
    if (visit == null) return;
    await (_db.update(_db.scheduledVisitTable)
          ..where((t) => t.scheduledVisitId.equals(localId)))
        .write(const ScheduledVisitTableCompanion(enabled: Value(false)));
    await (_db.update(_db.routeStopTable)
          ..where((t) => t.routeStopId.equals(visit.rescheduledFromStopId)))
        .write(const RouteStopTableCompanion(status: Value('absent')));
  }
}
