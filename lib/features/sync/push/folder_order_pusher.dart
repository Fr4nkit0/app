import '../domain/models/pending_change.dart';
import 'entity_pusher.dart';

/// The driver's order of the customers of a weekday folder (FT7 S5, S6).
///
/// Each save queues the whole order of the day; only the latest one of a
/// day is sent, the older ones are settled with it (the server replaces the
/// driver's order of that weekday with the last one it receives). A
/// customer travels by its server id: a folder only lists customers the
/// server already has. The record keeps the uuid it was queued with, so a
/// retry is the same record for the server.
class FolderOrderPusher implements EntityPusher {
  const FolderOrderPusher();

  @override
  PendingEntity get entity => PendingEntity.folderOrder;

  @override
  String get wireKey => 'folder_orders';

  @override
  Future<PushPlan> plan(List<PendingChange> changes) async {
    final latestByDay = <String, PendingChange>{};
    final settled = <int>[];
    for (final change in [...changes]..sort((a, b) => a.id.compareTo(b.id))) {
      final older = latestByDay[change.entityId];
      if (older != null) settled.add(older.id);
      latestByDay[change.entityId] = change;
    }
    return PushPlan(
      records: [for (final change in latestByDay.values) _record(change)],
      settled: settled,
    );
  }

  PushRecord _record(PendingChange change) {
    final uuid =
        change.payload?['uuid'] as String? ??
        'folder-${change.entityId}-${change.id}';
    final customers = change.payload?['customers'] as List? ?? const [];
    return PushRecord(
      uuid: uuid,
      localId: change.entityId,
      changeIds: [change.id],
      body: {
        'uuid': uuid,
        'day_of_week': int.parse(change.entityId),
        'customers': [
          for (final id in customers) {'id': id as int},
        ],
      },
    );
  }

  /// The server answers with the folder day, which the order already has.
  @override
  Future<void> applyAccepted(PushRecord record, int serverId) async {}
}
