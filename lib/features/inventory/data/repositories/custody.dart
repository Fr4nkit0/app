import 'package:drift/drift.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/inventory/domain/models/customer_container_balance.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';

/// The containers of each type a customer holds: the custody downloaded
/// from the server plus the container movements not yet sent.
///
/// The only module that writes custody. Every local container movement is
/// posted at once, and every download reconciles it with the server's
/// value, the same rule as the customer account (ADR 0003).
class Custody {
  Custody(this._db);

  final AppDatabase _db;

  /// Drops every custody row of [customerId], on this device only; nothing
  /// is queued. For a customer being forgotten locally.
  Future<void> forget(String customerId) => (_db.delete(
    _db.customerContainerBalanceTable,
  )..where((t) => t.customerId.equals(customerId))).go();

  /// Moves the custody of [containerType] held by [customerId] by [delta]
  /// (positive: holds more).
  Future<void> post(String customerId, String containerType, int delta) async {
    final existing = await (_db.select(
      _db.customerContainerBalanceTable,
    )..where((t) => _of(t, customerId, containerType))).getSingleOrNull();
    if (existing == null) {
      await _db
          .into(_db.customerContainerBalanceTable)
          .insert(
            CustomerContainerBalanceTableCompanion.insert(
              customerId: customerId,
              containerType: containerType,
              quantity: Value(delta),
            ),
          );
      return;
    }
    await (_db.update(
      _db.customerContainerBalanceTable,
    )..where((t) => _of(t, customerId, containerType))).write(
      CustomerContainerBalanceTableCompanion(
        quantity: Value(existing.quantity + delta),
        lastModifiedDate: Value(DateTime.now()),
      ),
    );
  }

  /// The containers of [containerType] [customerId] holds; 0 when none.
  Future<int> quantityOf(String customerId, String containerType) async =>
      (await (_db.select(
            _db.customerContainerBalanceTable,
          )..where((t) => _of(t, customerId, containerType))).getSingleOrNull())
          ?.quantity ??
      0;

  /// The custody of [customerId], one balance per container code.
  Stream<List<CustomerContainerBalance>> watch(String customerId) {
    return (_db.select(
      _db.customerContainerBalanceTable,
    )..where((t) => t.customerId.equals(customerId))).watch().map(
      (rows) => [
        for (final row in rows)
          CustomerContainerBalance(
            customerId: row.customerId,
            containerType: row.containerType,
            quantity: row.quantity,
          ),
      ],
    );
  }

  /// Delivered minus returned containers of [containerType] in the
  /// movements of [customerId] the server has not received yet (their own
  /// push, or the rental start, ending or quantity change that carries
  /// them, S13, S15), and in
  /// the local reversals of the sales and rental deliveries whose
  /// cancellation it has not received, plus the difference of the custody
  /// corrections it has not received.
  Future<int> pendingMovements(String customerId, String containerType) async {
    String pendingIds(int entity) =>
        '(SELECT entity_id FROM pending_changes '
        'WHERE entity = ?$entity AND status = ?4)';
    final row = await _db
        .customSelect(
          'SELECT (SELECT COALESCE(SUM(m.delivered_quantity - '
          'm.returned_quantity), 0) FROM container_movements m '
          'WHERE m.customer_id = ?1 AND m.container_type = ?2 '
          'AND (m.container_movement_id IN ${pendingIds(3)} '
          ' OR m.rental_start_id IN ${pendingIds(8)} '
          ' OR m.rental_ending_id IN ${pendingIds(9)} '
          ' OR m.rental_quantity_change_id IN ${pendingIds(10)} '
          ' OR (m.reverses_movement_id IS NOT NULL AND m.server_id IS NULL '
          '  AND (m.sale_id IN ${pendingIds(5)} '
          '   OR m.rental_delivery_id IN ${pendingIds(7)})))) '
          '+ (SELECT COALESCE(SUM(CAST(ROUND(b.counted - b.seen_balance) '
          'AS INTEGER)), 0) FROM balance_corrections b '
          "WHERE b.customer_id = ?1 AND b.target = 'containers' "
          'AND b.container_type = ?2 '
          'AND b.correction_id IN ${pendingIds(6)}) AS delta',
          variables: [
            Variable.withString(customerId),
            Variable.withString(containerType),
            Variable.withString(PendingEntity.containerMovement.wireName),
            Variable.withString(PendingStatus.pending.wireName),
            Variable.withString(PendingEntity.saleCancellation.wireName),
            Variable.withString(PendingEntity.balanceCorrection.wireName),
            Variable.withString(
              PendingEntity.rentalDeliveryCancellation.wireName,
            ),
            Variable.withString(PendingEntity.customerRentalStart.wireName),
            Variable.withString(PendingEntity.customerRentalEnding.wireName),
            Variable.withString(
              PendingEntity.customerRentalQuantityChange.wireName,
            ),
          ],
          readsFrom: {
            _db.containerMovementTable,
            _db.balanceCorrectionTable,
            _db.pendingChangeTable,
          },
        )
        .getSingle();
    return row.read<int>('delta');
  }

  /// Stores the custody the server computed for [customerId] and
  /// [containerType], plus the movements the server has not received yet.
  Future<void> reconcile(
    String customerId,
    String containerType,
    int serverBalance, {
    int? serverId,
    Value<bool> enabled = const Value.absent(),
  }) async {
    final pending = await pendingMovements(customerId, containerType);
    await _db
        .into(_db.customerContainerBalanceTable)
        .insertOnConflictUpdate(
          CustomerContainerBalanceTableCompanion.insert(
            customerId: customerId,
            containerType: containerType,
            quantity: Value(serverBalance + pending),
            enabled: enabled,
            serverId: serverId == null ? const Value.absent() : Value(serverId),
          ),
        );
  }

  /// The reversals the device wrote when it cancelled the sale [saleId]
  /// (see `InventoryRepository.reverseSaleMovements`): no server id yet,
  /// since the server writes its own.
  static Expression<bool> isLocalReversalOf(
    $ContainerMovementTableTable t,
    String saleId,
  ) =>
      t.saleId.equals(saleId) &
      t.reversesMovementId.isNotNull() &
      t.serverId.isNull();

  /// The reversals the device wrote when it cancelled the rental delivery
  /// [rentalDeliveryId], the same as [isLocalReversalOf].
  static Expression<bool> isLocalReversalOfRentalDelivery(
    $ContainerMovementTableTable t,
    String rentalDeliveryId,
  ) =>
      t.rentalDeliveryId.equals(rentalDeliveryId) &
      t.reversesMovementId.isNotNull() &
      t.serverId.isNull();

  static Expression<bool> _of(
    $CustomerContainerBalanceTableTable t,
    String customerId,
    String containerType,
  ) => t.customerId.equals(customerId) & t.containerType.equals(containerType);
}
