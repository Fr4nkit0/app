import 'package:drift/drift.dart';

import '../../../core/services/database.helper.dart';
import '../../inventory/data/repositories/inventory.repository.dart';
import '../../rentals/data/repositories/drift_rental_delivery.repository.dart';
import '../domain/models/pending_change.dart';
import 'entity_pusher.dart';
import 'references.dart';
import 'sale_cancellation_pusher.dart' show cancellationUuid;

/// Rental delivery cancellations (S5), after the container movements, the
/// same as the sale cancellations.
class RentalDeliveryCancellationPusher implements EntityPusher, RejectionAware {
  RentalDeliveryCancellationPusher(this._db, {DateTime Function()? today})
    : _deliveries = DriftRentalDeliveryRepository(_db),
      _inventory = DriftInventoryRepository(_db),
      _today = today ?? DateTime.now;

  static const missing = 'La entrega anulada ya no existe en el dispositivo.';

  final AppDatabase _db;
  final DriftRentalDeliveryRepository _deliveries;
  final DriftInventoryRepository _inventory;
  final DateTime Function() _today;

  @override
  PendingEntity get entity => PendingEntity.rentalDeliveryCancellation;

  @override
  String get wireKey => 'rental_delivery_cancellations';

  @override
  Future<PushPlan> plan(List<PendingChange> changes) async {
    final idsByDelivery = <String, List<int>>{};
    for (final c in changes) {
      idsByDelivery.putIfAbsent(c.entityId, () => []).add(c.id);
    }

    final records = <PushRecord>[];
    final rejections = <LocalRejection>[];
    for (final MapEntry(key: deliveryId, value: ids)
        in idsByDelivery.entries) {
      final delivery =
          await (_db.select(_db.rentalDeliveryTable)
                ..where((t) => t.rentalDeliveryId.equals(deliveryId)))
              .getSingleOrNull();
      if (delivery == null || delivery.cancelledAt == null) {
        rejections.add(LocalRejection(ids, missing));
        continue;
      }
      // The delivery waits for its open visit, so its cancellation waits too.
      if (await awaitsOpenVisit(_db, delivery.visitId, today: _today())) {
        continue;
      }

      final uuid = cancellationUuid('rental_delivery', deliveryId, ids.first);
      records.add(
        PushRecord(
          uuid: uuid,
          localId: deliveryId,
          changeIds: ids,
          body: {
            'uuid': uuid,
            ...reference(
              'rental_delivery',
              serverId: delivery.serverId,
              uuid: deliveryId,
            ),
            'cancelled_at': delivery.cancelledAt!.toUtc().toIso8601String(),
            'reason': delivery.cancellationReason,
          },
        ),
      );
    }
    return PushPlan(records: records, rejections: rejections);
  }

  /// The server answers the delivery's own id, which it already has.
  @override
  Future<void> applyAccepted(PushRecord record, int serverId) async {}

  /// The delivery counts again: in the units in favor, the truck stock and
  /// custody. A delivery the server refused itself counts nowhere, so its
  /// cancellation takes nothing back.
  @override
  Future<void> applyRejected(String localId, {Json? current}) async {
    if (await _deliveryRejected(localId)) return;
    await _deliveries.undoCancellation(localId);
    await _inventory.undoRentalDeliveryReversal(localId);
  }

  /// Whether the delivery [deliveryId] itself was rejected (the notice
  /// dismissed or not).
  Future<bool> _deliveryRejected(String deliveryId) async {
    final row =
        await (_db.select(_db.pendingChangeTable)
              ..where(
                (t) =>
                    t.entity.equals(PendingEntity.rentalDelivery.wireName) &
                    t.entityId.equals(deliveryId) &
                    (t.status.equals(PendingStatus.rejected.wireName) |
                        (t.status.equals(PendingStatus.dismissed.wireName) &
                            t.rejectionReason.isNotNull())),
              )
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }
}
