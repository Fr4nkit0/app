import 'package:drift/drift.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/inventory/data/repositories/truck_stock.dart';
import 'package:app/features/rentals/data/repositories/product_credits.dart';
import 'package:app/features/rentals/data/repositories/rental_delivery.repository.dart';
import 'package:app/features/rentals/domain/models/rental_delivery.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';

class DriftRentalDeliveryRepository implements RentalDeliveryRepository {
  DriftRentalDeliveryRepository(AppDatabase db)
    : _db = db,
      _queue = DriftPendingChangeRepository(db),
      _credits = ProductCredits(db),
      _stock = TruckStock(db);

  final AppDatabase _db;
  final PendingChangeRepository _queue;
  final ProductCredits _credits;
  final TruckStock _stock;

  @override
  Future<void> saveDelivery(RentalDelivery delivery) async {
    await _db
        .into(_db.rentalDeliveryTable)
        .insert(
          RentalDeliveryTableCompanion.insert(
            rentalDeliveryId: Value(delivery.id),
            customerId: delivery.customerId,
            visitId: Value(delivery.visitId),
            deliveryDate: Value(delivery.date),
            notes: Value(delivery.notes),
          ),
        );
    for (final line in delivery.lines) {
      await _db
          .into(_db.rentalDeliveryLineTable)
          .insert(
            RentalDeliveryLineTableCompanion.insert(
              rentalDeliveryId: delivery.id,
              productId: line.productId,
              quantity: line.quantity,
            ),
          );
      await _move(delivery.customerId, line, -1);
    }

    await _queue.enqueue(
      entity: PendingEntity.rentalDelivery,
      entityId: delivery.id,
      action: PendingAction.insert,
      payload: {
        'rentalDeliveryId': delivery.id,
        'customerId': delivery.customerId,
        'visitId': delivery.visitId,
        'date': delivery.date.toIso8601String(),
        'notes': delivery.notes,
        'items': [
          for (final line in delivery.lines)
            {'productId': line.productId, 'quantity': line.quantity},
        ],
      },
    );
  }

  @override
  Future<RentalDelivery?> findDelivery(String id) async {
    final row = await (_db.select(
      _db.rentalDeliveryTable,
    )..where((t) => t.rentalDeliveryId.equals(id))).getSingleOrNull();
    if (row == null) return null;
    final lines = await (_db.select(
      _db.rentalDeliveryLineTable,
    )..where((t) => t.rentalDeliveryId.equals(id))).get();
    return RentalDelivery(
      id: row.rentalDeliveryId,
      customerId: row.customerId,
      date: row.deliveryDate,
      visitId: row.visitId,
      notes: row.notes,
      cancelledAt: row.cancelledAt,
      lines: [
        for (final line in lines)
          RentalDeliveryLine(
            productId: line.productId,
            quantity: line.quantity,
          ),
      ],
    );
  }

  @override
  Future<bool> isRejected(String id) async {
    final row =
        await (_db.select(_db.pendingChangeTable)
              ..where(
                (t) =>
                    t.entity.equals(PendingEntity.rentalDelivery.wireName) &
                    t.entityId.equals(id) &
                    DriftPendingChangeRepository.isRejection(t),
              )
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  @override
  Future<void> cancelDelivery(
    RentalDelivery delivery, {
    required DateTime at,
    String? reason,
    bool queue = true,
  }) async {
    await (_db.update(
      _db.rentalDeliveryTable,
    )..where((t) => t.rentalDeliveryId.equals(delivery.id))).write(
      RentalDeliveryTableCompanion(
        cancelledAt: Value(at),
        cancellationReason: Value(reason),
        lastModifiedDate: Value(at),
      ),
    );
    for (final line in delivery.lines) {
      await _move(delivery.customerId, line, 1);
    }

    if (!queue) return;
    await _queue.enqueue(
      entity: PendingEntity.rentalDeliveryCancellation,
      entityId: delivery.id,
      action: PendingAction.insert,
      payload: {
        'rentalDeliveryId': delivery.id,
        'cancelledAt': at.toIso8601String(),
        'reason': reason,
      },
    );
  }

  /// Gives the units of the rental delivery [id] back to the customer's
  /// units in favor and to the truck when the server refused it; a
  /// cancelled delivery already gave them back. Nothing is queued.
  Future<void> undoDelivery(String id) async {
    final delivery = await findDelivery(id);
    if (delivery == null || delivery.isCancelled) return;
    for (final line in delivery.lines) {
      await _move(delivery.customerId, line, 1);
    }
  }

  /// Takes back the cancellation of the rental delivery [id] when the
  /// server refused it: the delivery counts again in the customer's units
  /// in favor and in the truck stock. Nothing is queued.
  Future<void> undoCancellation(String id) async {
    final delivery = await findDelivery(id);
    if (delivery == null || !delivery.isCancelled) return;
    await (_db.update(
      _db.rentalDeliveryTable,
    )..where((t) => t.rentalDeliveryId.equals(id))).write(
      RentalDeliveryTableCompanion(
        cancelledAt: const Value(null),
        cancellationReason: const Value(null),
        lastModifiedDate: Value(DateTime.now()),
      ),
    );
    for (final line in delivery.lines) {
      await _move(delivery.customerId, line, -1);
    }
  }

  /// Takes the units of [line] from ([sign] -1) or gives them back to
  /// ([sign] 1) the truck stock and the customer's units in favor, which may
  /// go below zero: the server accepts the delivery and flags it.
  Future<void> _move(
    String customerId,
    RentalDeliveryLine line,
    int sign,
  ) async {
    await _stock.move(line.productId, sign * line.quantity);
    await _credits.post(customerId, line.productId, sign * line.quantity);
  }
}
