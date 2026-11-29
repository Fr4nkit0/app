import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/services/database.helper.dart';
import 'pull_applier.dart';

/// Today's rental deliveries (S5), carried only by the bootstrap so a
/// reinstalled device rebuilds the day's work; the incremental pull does
/// not send them, the same as sales.
///
/// Rows are written directly, never through the rental delivery
/// repository: the server's units in favor and truck inventory already
/// count these deliveries, so they move no units or stock and nothing is
/// queued for push. A cancelled delivery is stored as cancelled.
class RentalDeliveryApplier {
  RentalDeliveryApplier(this._db);

  final AppDatabase _db;

  /// A delivery already on the device (by client uuid or server id) is only
  /// linked to its server id, so a delivery not sent yet keeps its local
  /// rows. Lines whose product the download did not carry are dropped.
  Future<void> storeToday(List<Json> deliveries, PullContext context) async {
    for (final d in deliveries) {
      final serverId = d['id'] as int;
      final clientUuid = d['client_uuid'] as String?;
      final existing =
          await (_db.select(_db.rentalDeliveryTable)
                ..where(
                  (t) =>
                      t.serverId.equals(serverId) |
                      (clientUuid == null
                          ? const Constant(false)
                          : t.rentalDeliveryId.equals(clientUuid)),
                )
                ..limit(1))
              .getSingleOrNull();
      if (existing != null) {
        await (_db.update(_db.rentalDeliveryTable)..where(
              (t) => t.rentalDeliveryId.equals(existing.rentalDeliveryId),
            ))
            .write(RentalDeliveryTableCompanion(serverId: Value(serverId)));
        context.ids.recordRentalDelivery(serverId, existing.rentalDeliveryId);
        continue;
      }
      final customerId = await context.ids.customer(d['customer_id'] as int?);
      if (customerId == null) continue;

      final deliveryId = clientUuid ?? const Uuid().v4();
      final cancelledAt = d['cancelled_at'] as String?;
      await _db
          .into(_db.rentalDeliveryTable)
          .insert(
            RentalDeliveryTableCompanion.insert(
              rentalDeliveryId: Value(deliveryId),
              customerId: customerId,
              visitId: Value(
                await context.ids.stopOfVisit(d['visit_id'] as int?),
              ),
              deliveryDate: Value(
                DateTime.parse(d['date'] as String).toLocal(),
              ),
              notes: Value(d['notes'] as String?),
              cancelledAt: Value(
                cancelledAt == null
                    ? null
                    : DateTime.parse(cancelledAt).toLocal(),
              ),
              serverId: Value(serverId),
            ),
          );
      context.ids.recordRentalDelivery(serverId, deliveryId);
      for (final line in jsonList(d['details'])) {
        final productId = await context.ids.product(
          line['product_id'] as int?,
        );
        if (productId == null) continue;
        await _db
            .into(_db.rentalDeliveryLineTable)
            .insert(
              RentalDeliveryLineTableCompanion.insert(
                rentalDeliveryId: deliveryId,
                productId: productId,
                quantity: toDouble(line['quantity']).round(),
              ),
            );
      }
    }
  }
}
