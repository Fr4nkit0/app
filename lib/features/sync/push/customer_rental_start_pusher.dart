import 'package:drift/drift.dart';

import '../../../core/config/app_config.dart';
import '../../../core/services/database.helper.dart';
import '../../rentals/data/repositories/drift_rental.repository.dart';
import '../domain/models/pending_change.dart';
import 'entity_pusher.dart';
import 'references.dart';
import 'rental_record_order.dart';

/// Rentals the driver started from the app (S17 a): the server charges the
/// first fee, credits the included units and answers the rental's id. Sent
/// before the sales and container movements made with them. A refused start
/// takes the local rental and its credited units back.
///
/// With [rentalDeliveries] (the server deploy of S13, S15) it references
/// its visit by server id or uuid, says how many dispensers the rental
/// covered when it was started (`quantity`, frozen in the queued start: a
/// later change goes as a quantity change of its own) and how many it
/// delivered (`dispensers_delivered`,
/// which wins over the older bool, so only the count goes): the server
/// records that delivery with the start, so the movement is never pushed
/// on its own, and a refused start takes it back too. Off, the body stays
/// as before.
class CustomerRentalStartPusher implements EntityPusher, RejectionAware {
  CustomerRentalStartPusher(
    this._db, {
    DateTime Function()? today,
    this.rentalDeliveries = rentalDeliveriesEnabled,
  }) : _rentals = DriftRentalRepository(_db),
       _today = today ?? DateTime.now;

  static const missing = 'El alquiler ya no existe en el dispositivo.';
  static String unknownProduct(String name) =>
      'Producto desconocido: $name. Sincronizá el catálogo primero.';

  final AppDatabase _db;
  final DriftRentalRepository _rentals;
  final DateTime Function() _today;

  /// Whether the start carries its visit reference and the dispenser.
  final bool rentalDeliveries;

  @override
  PendingEntity get entity => PendingEntity.customerRentalStart;

  @override
  String get wireKey => 'customer_rental_starts';

  @override
  Future<PushPlan> plan(List<PendingChange> changes) async {
    final byRental = <String, List<PendingChange>>{};
    for (final c in changes) {
      byRental.putIfAbsent(c.entityId, () => []).add(c);
    }

    final order = await RentalRecordOrder.load(
      _db,
      today: _today(),
      rentalDeliveries: rentalDeliveries,
    );
    final records = <PushRecord>[];
    final rejections = <LocalRejection>[];
    for (final MapEntry(key: rentalId, value: queued) in byRental.entries) {
      final ids = [for (final c in queued) c.id];
      final rental = await (_db.select(
        _db.customerRentalTable,
      )..where((t) => t.rentalId.equals(rentalId))).getSingleOrNull();
      final product = rental == null
          ? null
          : await (_db.select(_db.productTable)
                  ..where((t) => t.productId.equals(rental.productId)))
                .getSingleOrNull();
      final payload = queued.first.payload ?? const <String, dynamic>{};
      final startedAt = payload[DriftRentalRepository.startedAtKey] as String?;
      final visitId = startVisitOf(queued);
      if (rental == null || product == null || startedAt == null) {
        rejections.add(LocalRejection(ids, missing));
        continue;
      }
      if (product.serverId == null) {
        rejections.add(LocalRejection(ids, unknownProduct(product.name)));
        continue;
      }
      // Its visit is still open: it waits so it travels linked to it.
      if (await awaitsOpenVisit(_db, visitId, today: _today())) continue;
      // An earlier record of the rental still waits: it goes first.
      if (await order.waitsForEarlier(entity, rentalId, rentalId: rentalId)) {
        continue;
      }
      final visit = await resolveVisit(_db, visitId);

      records.add(
        PushRecord(
          uuid: rentalId,
          changeIds: ids,
          body: {
            'uuid': rentalId,
            ...await customerReference(_db, rental.customerId),
            'product_id': product.serverId,
            'started_at': DateTime.parse(startedAt).toUtc().toIso8601String(),
            if (!rentalDeliveries && visit != null) 'visit_uuid': visit.visitId,
            if (rentalDeliveries) ...{
              if (visit != null)
                ...reference(
                  'visit',
                  serverId: visit.serverId,
                  uuid: visit.visitId,
                ),
              // The quantity it was made with: a change made since goes as
              // a change of its own, after the start.
              'quantity': payload[DriftRentalRepository.quantityKey] is int
                  ? payload[DriftRentalRepository.quantityKey] as int
                  : await _rentals.startQuantityOf(rentalId) ?? rental.quantity,
              'dispensers_delivered': await carriedDispensers(
                _db,
                (t) => t.rentalStartId.equals(rentalId),
              ),
            },
          },
        ),
      );
    }
    return PushPlan(records: records, rejections: rejections);
  }

  /// The server answers the rental's id, which the pull matches next.
  @override
  Future<void> applyAccepted(PushRecord record, int serverId) =>
      (_db.update(_db.customerRentalTable)..where(
            (t) => t.rentalId.equals(record.localId) & t.serverId.isNull(),
          ))
          .write(CustomerRentalTableCompanion(serverId: Value(serverId)));

  @override
  Future<void> applyRejected(String localId, {Json? current}) =>
      _rentals.undoStart(localId);
}
