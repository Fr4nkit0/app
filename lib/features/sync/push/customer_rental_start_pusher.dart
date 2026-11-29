import 'package:drift/drift.dart';

import '../../../core/services/database.helper.dart';
import '../../rentals/data/repositories/drift_rental.repository.dart';
import '../domain/models/pending_change.dart';
import 'entity_pusher.dart';
import 'references.dart';

/// Rentals the driver started from the app (S17 a): the server charges the
/// first fee, credits the included units and answers the rental's id. Sent
/// before the sales and container movements made with them. A refused start
/// takes the local rental and its credited units back.
class CustomerRentalStartPusher implements EntityPusher, RejectionAware {
  CustomerRentalStartPusher(this._db, {DateTime Function()? today})
    : _rentals = DriftRentalRepository(_db),
      _today = today ?? DateTime.now;

  static const missing = 'El alquiler ya no existe en el dispositivo.';
  static String unknownProduct(String name) =>
      'Producto desconocido: $name. Sincronizá el catálogo primero.';

  final AppDatabase _db;
  final DriftRentalRepository _rentals;
  final DateTime Function() _today;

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
      final visitId = payload[DriftRentalRepository.visitIdKey] as String?;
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
            if (visit != null) 'visit_uuid': visit.visitId,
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
