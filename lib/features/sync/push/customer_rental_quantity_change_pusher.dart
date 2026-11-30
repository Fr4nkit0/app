import 'package:drift/drift.dart';

import '../../../core/services/database.helper.dart';
import '../../rentals/data/repositories/drift_rental.repository.dart';
import '../domain/models/pending_change.dart';
import 'entity_pusher.dart';
import 'references.dart';
import 'rental_record_order.dart';

/// The driver changed how many dispensers a rental covers (S15,
/// `customer_rental_quantity_changes`): sent after the rental starts and
/// before the sales, only with RENTAL_DELIVERIES (the server deploy). The
/// dispensers it moved now travel with it (`dispensers_moved`), never on
/// their own, and so does its visit, waiting while that visit is open; the
/// server reads the visit only when dispensers moved. A refused change
/// takes the local quantity and those dispensers back; the server's
/// rejections are Spanish texts, so only the status counts.
class CustomerRentalQuantityChangePusher
    implements EntityPusher, RejectionAware {
  CustomerRentalQuantityChangePusher(this._db, {DateTime Function()? today})
    : _rentals = DriftRentalRepository(_db),
      _today = today ?? DateTime.now;

  static const missing =
      'El cambio de cantidad del alquiler ya no existe en el dispositivo.';
  static String unknownProduct(String name) =>
      'Producto desconocido: $name. Sincronizá el catálogo primero.';

  final AppDatabase _db;
  final DriftRentalRepository _rentals;
  final DateTime Function() _today;

  @override
  PendingEntity get entity => PendingEntity.customerRentalQuantityChange;

  @override
  String get wireKey => 'customer_rental_quantity_changes';

  @override
  Future<PushPlan> plan(List<PendingChange> changes) async {
    final idsByChange = <String, List<int>>{};
    for (final c in changes) {
      idsByChange.putIfAbsent(c.entityId, () => []).add(c.id);
    }

    final order = await RentalRecordOrder.load(
      _db,
      today: _today(),
      rentalDeliveries: true,
    );
    final records = <PushRecord>[];
    final rejections = <LocalRejection>[];
    for (final MapEntry(key: changeId, value: ids) in idsByChange.entries) {
      final change = await (_db.select(
        _db.customerRentalQuantityChangeTable,
      )..where((t) => t.changeId.equals(changeId))).getSingleOrNull();
      final product = change == null
          ? null
          : await (_db.select(_db.productTable)
                  ..where((t) => t.productId.equals(change.productId)))
                .getSingleOrNull();
      if (change == null || product == null) {
        rejections.add(LocalRejection(ids, missing));
        continue;
      }
      if (product.serverId == null) {
        rejections.add(LocalRejection(ids, unknownProduct(product.name)));
        continue;
      }
      final moved = await quantityChangeMoved(_db, changeId);
      // The visit only matters with dispensers moved; then an open one
      // holds the change so it travels linked to it.
      final visitId = quantityChangeVisitOf(change, moved);
      if (await awaitsOpenVisit(_db, visitId, today: _today())) continue;
      // An earlier record of the rental still waits: it goes first.
      if (await order.waitsForEarlier(
        entity,
        changeId,
        rentalId: change.rentalId,
      )) {
        continue;
      }
      final visit = await resolveVisit(_db, visitId);

      records.add(
        PushRecord(
          uuid: changeId,
          changeIds: ids,
          body: {
            'uuid': changeId,
            ...await customerReference(_db, change.customerId),
            'product_id': product.serverId,
            'quantity': change.quantity,
            'changed_at': change.changedAt.toUtc().toIso8601String(),
            if (visit != null)
              ...reference(
                'visit',
                serverId: visit.serverId,
                uuid: visit.visitId,
              ),
            'dispensers_moved': moved,
          },
        ),
      );
    }
    return PushPlan(records: records, rejections: rejections);
  }

  /// The server answers the rental's id; kept on the change.
  @override
  Future<void> applyAccepted(PushRecord record, int serverId) =>
      (_db.update(
        _db.customerRentalQuantityChangeTable,
      )..where((t) => t.changeId.equals(record.localId))).write(
        CustomerRentalQuantityChangeTableCompanion(serverId: Value(serverId)),
      );

  @override
  Future<void> applyRejected(String localId, {Json? current}) =>
      _rentals.undoQuantityChange(localId);
}
