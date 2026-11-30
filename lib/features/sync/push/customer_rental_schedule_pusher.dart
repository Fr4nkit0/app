import 'package:uuid/uuid.dart';

import '../../../core/services/database.helper.dart';
import '../../rentals/data/repositories/drift_rental.repository.dart';
import '../domain/models/pending_change.dart';
import 'entity_pusher.dart';
import 'references.dart';

/// Charge days the driver loaded for an undated rental (S17 b), sent last.
/// The server charges a day of today or before right away; it refuses a
/// rental that is not active ("El cliente no tiene un alquiler activo de ese
/// producto.") or already dated ("El alquiler ya tiene día de cobro."),
/// which leaves the rental undated again on the device.
class CustomerRentalSchedulePusher implements EntityPusher, RejectionAware {
  CustomerRentalSchedulePusher(this._db)
    : _rentals = DriftRentalRepository(_db);

  static const missing = 'El alquiler ya no existe en el dispositivo.';
  static String unknownProduct(String name) =>
      'Producto desconocido: $name. Sincronizá el catálogo primero.';

  final AppDatabase _db;
  final DriftRentalRepository _rentals;

  @override
  PendingEntity get entity => PendingEntity.customerRentalSchedule;

  @override
  String get wireKey => 'customer_rental_schedules';

  @override
  Future<PushPlan> plan(List<PendingChange> changes) async {
    final byRental = <String, List<PendingChange>>{};
    for (final c in changes) {
      byRental.putIfAbsent(c.entityId, () => []).add(c);
    }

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
      final payload = queued.last.payload ?? const <String, dynamic>{};
      final chargeOn = payload[DriftRentalRepository.chargeOnKey] as String?;
      if (rental == null || product == null || chargeOn == null) {
        rejections.add(LocalRejection(ids, missing));
        continue;
      }
      if (product.serverId == null) {
        rejections.add(LocalRejection(ids, unknownProduct(product.name)));
        continue;
      }

      final uuid = scheduleUuid(rentalId, ids.first);
      records.add(
        PushRecord(
          uuid: uuid,
          localId: rentalId,
          changeIds: ids,
          body: {
            'uuid': uuid,
            ...await customerReference(_db, rental.customerId),
            'product_id': product.serverId,
            'charge_on': chargeOn,
          },
        ),
      );
    }
    return PushPlan(records: records, rejections: rejections);
  }

  /// The pull brings the dated rental back.
  @override
  Future<void> applyAccepted(PushRecord record, int serverId) async {}

  @override
  Future<void> applyRejected(String localId, {Json? current}) =>
      _rentals.undoSchedule(localId);
}

/// The client uuid of a charge day: the same queued change always sends
/// the same one.
String scheduleUuid(String rentalId, int changeId) => const Uuid().v5(
  Namespace.url.value,
  'customer-rental-schedule/$rentalId/$changeId',
);
