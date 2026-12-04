import 'package:drift/drift.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/rentals/domain/models/units_in_favor.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';

/// The units of each product a customer holds in their favor: the balance
/// downloaded from the server minus the prepaid units of the sales and the
/// units of the rental deliveries it has not received yet (a pending
/// cancellation gives them back), the same rule as the customer account
/// (ADR 0003).
///
/// The only module that writes `customer_product_credits`.
class ProductCredits {
  ProductCredits(this._db);

  final AppDatabase _db;

  Expression<bool> _of(
    $CustomerProductCreditTableTable t,
    String customerId,
    String productId,
  ) => t.customerId.equals(customerId) & t.productId.equals(productId);

  /// The units of [productId] [customerId] holds on this device; 0 when
  /// there is no row.
  Future<int> unitsOf(String customerId, String productId) async =>
      (await (_db.select(
            _db.customerProductCreditTable,
          )..where((t) => _of(t, customerId, productId))).getSingleOrNull())
          ?.balance ??
      0;

  /// Moves the units of [productId] held by [customerId] by [delta]
  /// (positive: holds more).
  Future<void> post(String customerId, String productId, int delta) async {
    if (delta == 0) return;
    final existing = await (_db.select(
      _db.customerProductCreditTable,
    )..where((t) => _of(t, customerId, productId))).getSingleOrNull();
    if (existing == null) {
      await _db
          .into(_db.customerProductCreditTable)
          .insert(
            CustomerProductCreditTableCompanion.insert(
              customerId: customerId,
              productId: productId,
              balance: Value(delta),
            ),
          );
      return;
    }
    await (_db.update(
      _db.customerProductCreditTable,
    )..where((t) => _of(t, customerId, productId))).write(
      CustomerProductCreditTableCompanion(
        balance: Value(existing.balance + delta),
        lastModifiedDate: Value(DateTime.now()),
      ),
    );
  }

  /// Gives back ([sign] 1) or takes again ([sign] -1) the prepaid units of
  /// every line of the sale [saleId].
  Future<void> postSale(String saleId, int sign) async {
    final sale = await (_db.select(
      _db.saleTable,
    )..where((t) => t.saleId.equals(saleId))).getSingleOrNull();
    if (sale == null) return;
    final lines = await (_db.select(
      _db.saleItemTable,
    )..where((t) => t.saleId.equals(saleId))).get();
    for (final line in lines) {
      await post(sale.customerId, line.productId, sign * line.prepaidQuantity);
    }
  }

  /// Stores the units the server computed for [customerId] and
  /// [productId], minus the prepaid units it has not received yet.
  Future<void> reconcile(
    String customerId,
    String productId,
    int serverBalance, {
    int? serverId,
    int? lastMovementId,
  }) async {
    final pending = await pendingDelta(customerId, productId);
    await _db
        .into(_db.customerProductCreditTable)
        .insertOnConflictUpdate(
          CustomerProductCreditTableCompanion.insert(
            customerId: customerId,
            productId: productId,
            balance: Value(serverBalance + pending),
            lastMovementId: Value(lastMovementId),
            serverId: serverId == null ? const Value.absent() : Value(serverId),
          ),
        );
  }

  /// Minus the prepaid units of the pending sales of [customerId] and
  /// [productId], plus those of the sales whose cancellation is pending; and
  /// the same with the units of its pending rental deliveries and of those
  /// whose cancellation is pending; plus the difference of its pending
  /// units corrections.
  Future<int> pendingDelta(String customerId, String productId) async {
    String pendingIds(int entity) =>
        '(SELECT entity_id FROM pending_changes '
        'WHERE entity = ?$entity AND status = ?5)';
    String prepaid(int entity) =>
        '(SELECT COALESCE(SUM(i.prepaid_quantity), 0) FROM sale_items i '
        'JOIN sales s ON s.sale_id = i.sale_id '
        'WHERE s.customer_id = ?1 AND i.product_id = ?2 AND s.sale_id IN '
        '${pendingIds(entity)})';
    String delivered(int entity) =>
        '(SELECT COALESCE(SUM(l.quantity), 0) FROM rental_delivery_lines l '
        'JOIN rental_deliveries d '
        'ON d.rental_delivery_id = l.rental_delivery_id '
        'WHERE d.customer_id = ?1 AND l.product_id = ?2 '
        'AND d.rental_delivery_id IN ${pendingIds(entity)})';
    const corrected =
        '(SELECT COALESCE(SUM(b.counted - b.seen_balance), 0) '
        'FROM balance_corrections b '
        "WHERE b.customer_id = ?1 AND b.target = 'units' "
        'AND b.product_id = ?2 AND b.correction_id IN '
        '(SELECT entity_id FROM pending_changes '
        'WHERE entity = ?8 AND status = ?5))';
    final row = await _db
        .customSelect(
          'SELECT ${prepaid(4)} - ${prepaid(3)} '
          '+ ${delivered(7)} - ${delivered(6)} + $corrected AS delta',
          variables: [
            Variable.withString(customerId),
            Variable.withString(productId),
            Variable.withString(PendingEntity.sale.wireName),
            Variable.withString(PendingEntity.saleCancellation.wireName),
            Variable.withString(PendingStatus.pending.wireName),
            Variable.withString(PendingEntity.rentalDelivery.wireName),
            Variable.withString(
              PendingEntity.rentalDeliveryCancellation.wireName,
            ),
            Variable.withString(PendingEntity.balanceCorrection.wireName),
          ],
          readsFrom: {
            _db.saleTable,
            _db.saleItemTable,
            _db.rentalDeliveryTable,
            _db.rentalDeliveryLineTable,
            _db.balanceCorrectionTable,
            _db.pendingChangeTable,
          },
        )
        .getSingle();
    return row.read<int>('delta');
  }

  /// Drops the units of [customerId] the server no longer lists: every
  /// product but [keepProductIds]. For the bootstrap, which lists them all.
  Future<void> dropOthers(String customerId, Set<String> keepProductIds) =>
      (_db.delete(_db.customerProductCreditTable)..where(
            (t) =>
                t.customerId.equals(customerId) &
                t.productId.isNotIn(keepProductIds),
          ))
          .go();

  /// Drops every row of [customerId], on this device only.
  Future<void> forget(String customerId) => (_db.delete(
    _db.customerProductCreditTable,
  )..where((t) => t.customerId.equals(customerId))).go();

  /// The units of [customerId], one per product, with the product name.
  Stream<List<UnitsInFavor>> watch(String customerId) {
    final query =
        _db.select(_db.customerProductCreditTable).join([
            innerJoin(
              _db.productTable,
              _db.productTable.productId.equalsExp(
                _db.customerProductCreditTable.productId,
              ),
            ),
          ])
          ..where(_db.customerProductCreditTable.customerId.equals(customerId))
          ..orderBy([OrderingTerm.asc(_db.productTable.name)]);
    return query.watch().map(
      (rows) => [
        for (final row in rows)
          UnitsInFavor(
            productId: row.readTable(_db.customerProductCreditTable).productId,
            productName: row.readTable(_db.productTable).name,
            units: row.readTable(_db.customerProductCreditTable).balance,
          ),
      ],
    );
  }
}
