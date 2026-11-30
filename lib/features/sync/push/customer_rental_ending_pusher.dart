import 'package:uuid/uuid.dart';

import '../../../core/config/app_config.dart';
import '../../../core/services/database.helper.dart';
import '../../rentals/data/repositories/drift_rental.repository.dart';
import '../domain/models/pending_change.dart';
import 'entity_pusher.dart';
import 'references.dart';
import 'rental_record_order.dart';

/// Rental subscriptions the driver ended (S12): the server answers with the
/// subscription's id, or rejects an ending of a customer without an active
/// one, which brings the subscription back on the device.
///
/// With [rentalDeliveries] (the server deploy of S13) it references the
/// visit it was made in, waiting while that visit is open, and says
/// how many dispensers came back (`dispensers_returned`, S15, which wins
/// over the older bool, so only the count goes): the server records that
/// return with the ending, so the movement is never pushed on its own, and
/// a refused ending takes it back too. Off, the body stays as before.
class CustomerRentalEndingPusher implements EntityPusher, RejectionAware {
  CustomerRentalEndingPusher(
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

  /// Whether the ending carries its visit reference and the dispenser.
  final bool rentalDeliveries;

  @override
  PendingEntity get entity => PendingEntity.customerRentalEnding;

  @override
  String get wireKey => 'customer_rental_endings';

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
      // The latest ending carries what the driver last chose.
      final payload = queued.last.payload ?? const <String, dynamic>{};
      final endedAt = payload[DriftRentalRepository.endedAtKey] as String?;
      final reason = payload[DriftRentalRepository.reasonKey] as String?;
      if (rental == null ||
          product == null ||
          endedAt == null ||
          reason == null) {
        rejections.add(LocalRejection(ids, missing));
        continue;
      }
      if (product.serverId == null) {
        rejections.add(LocalRejection(ids, unknownProduct(product.name)));
        continue;
      }

      final visitId = endingVisitOf(queued, rentalDeliveries: rentalDeliveries);
      // Its visit is still open: it waits so it travels linked to it.
      if (await awaitsOpenVisit(_db, visitId, today: _today())) continue;
      // An earlier record of the rental still waits: it goes first.
      if (await order.waitsForEarlier(entity, rentalId, rentalId: rentalId)) {
        continue;
      }
      final visit = rentalDeliveries ? await resolveVisit(_db, visitId) : null;

      final uuid = endingUuid(rentalId, ids.first);
      records.add(
        PushRecord(
          uuid: uuid,
          localId: rentalId,
          changeIds: ids,
          body: {
            'uuid': uuid,
            ...await customerReference(_db, rental.customerId),
            'product_id': product.serverId,
            'ended_at': DateTime.parse(endedAt).toUtc().toIso8601String(),
            'reason': reason,
            if (rentalDeliveries) ...{
              if (visit != null)
                ...reference(
                  'visit',
                  serverId: visit.serverId,
                  uuid: visit.visitId,
                ),
              'dispensers_returned': await carriedDispensers(
                _db,
                (t) => t.rentalEndingId.equals(rentalId),
              ),
            },
          },
        ),
      );
    }
    return PushPlan(records: records, rejections: rejections);
  }

  /// The server answers the subscription's id, which the row already has.
  @override
  Future<void> applyAccepted(PushRecord record, int serverId) async {}

  @override
  Future<void> applyRejected(String localId, {Json? current}) =>
      _rentals.undoEnding(localId);
}

/// The client uuid of an ending: the same queued change always sends the
/// same one, and a later ending of the same subscription a new one.
String endingUuid(String rentalId, int changeId) => const Uuid().v5(
  Namespace.url.value,
  'customer-rental-ending/$rentalId/$changeId',
);
