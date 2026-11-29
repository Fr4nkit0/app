import 'package:drift/drift.dart';

import '../../../core/services/database.helper.dart';
import '../../rentals/data/repositories/drift_rental_delivery.repository.dart';
import '../domain/models/pending_change.dart';
import 'entity_pusher.dart';
import 'references.dart';

/// Rental deliveries (S5): units delivered fully paid with the customer's
/// units in favor, with no sale. Sent after the rental starts and the
/// visits, and before the container movements made with them.
class RentalDeliveryPusher implements EntityPusher, RejectionAware {
  RentalDeliveryPusher(this._db, {DateTime Function()? today})
    : _deliveries = DriftRentalDeliveryRepository(_db),
      _today = today ?? DateTime.now;

  static const missing = 'La entrega ya no existe en el dispositivo.';
  static const empty = 'La entrega no tiene productos.';
  static String unknownProduct(String name) =>
      'Producto desconocido: $name. Sincronizá el catálogo primero.';

  final AppDatabase _db;
  final DriftRentalDeliveryRepository _deliveries;
  final DateTime Function() _today;

  @override
  PendingEntity get entity => PendingEntity.rentalDelivery;

  @override
  String get wireKey => 'rental_deliveries';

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
      if (delivery == null) {
        rejections.add(LocalRejection(ids, missing));
        continue;
      }
      // Its visit is still open: it waits so it travels linked to it.
      if (await awaitsOpenVisit(_db, delivery.visitId, today: _today())) {
        continue;
      }
      final lines =
          await (_db.select(_db.rentalDeliveryLineTable).join([
                  innerJoin(
                    _db.productTable,
                    _db.productTable.productId.equalsExp(
                      _db.rentalDeliveryLineTable.productId,
                    ),
                  ),
                ])
                ..where(
                  _db.rentalDeliveryLineTable.rentalDeliveryId.equals(
                    deliveryId,
                  ),
                )
                ..orderBy([
                  OrderingTerm.asc(_db.rentalDeliveryLineTable.rowId),
                ]))
              .get();
      if (lines.isEmpty) {
        rejections.add(LocalRejection(ids, empty));
        continue;
      }
      final unknown = [
        for (final l in lines)
          if (l.readTable(_db.productTable).serverId == null)
            l.readTable(_db.productTable).name,
      ];
      if (unknown.isNotEmpty) {
        rejections.add(LocalRejection(ids, unknownProduct(unknown.first)));
        continue;
      }
      // The server takes each product once: lines of the same product add up.
      final quantityByProduct = <int, int>{};
      for (final l in lines) {
        final productId = l.readTable(_db.productTable).serverId!;
        quantityByProduct[productId] =
            (quantityByProduct[productId] ?? 0) +
            l.readTable(_db.rentalDeliveryLineTable).quantity;
      }

      final visit = await resolveVisit(_db, delivery.visitId);
      records.add(
        PushRecord(
          uuid: deliveryId,
          changeIds: ids,
          body: {
            'uuid': deliveryId,
            ...await customerReference(_db, delivery.customerId),
            if (visit != null)
              ...reference(
                'visit',
                serverId: visit.serverId,
                uuid: visit.visitId,
              ),
            'date': delivery.deliveryDate.toUtc().toIso8601String(),
            'notes': delivery.notes,
            'details': [
              for (final MapEntry(key: productId, value: quantity)
                  in quantityByProduct.entries)
                {'product_id': productId, 'quantity': quantity},
            ],
          },
        ),
      );
    }
    return PushPlan(records: records, rejections: rejections);
  }

  @override
  Future<void> applyAccepted(PushRecord record, int serverId) async {
    await (_db.update(_db.rentalDeliveryTable)
          ..where((t) => t.rentalDeliveryId.equals(record.uuid)))
        .write(RentalDeliveryTableCompanion(serverId: Value(serverId)));
  }

  /// The server never took the units: they go back to the customer's units
  /// in favor and to the truck.
  @override
  Future<void> applyRejected(String localId, {Json? current}) =>
      _deliveries.undoDelivery(localId);
}
