import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/features/inventory/data/repositories/custody.dart';
import 'package:app/features/payments/data/repositories/customer_account.dart';
import 'package:app/features/rentals/data/repositories/product_credits.dart';
import 'package:app/features/rentals/data/repositories/rental.repository.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/domain/models/units_in_favor.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';

class DriftRentalRepository implements RentalRepository {
  DriftRentalRepository(this._db)
    : _queue = DriftPendingChangeRepository(_db),
      _credits = ProductCredits(_db),
      _account = CustomerAccount(_db),
      _custody = Custody(_db);

  final AppDatabase _db;
  final PendingChangeRepository _queue;
  final ProductCredits _credits;
  final CustomerAccount _account;
  final Custody _custody;

  /// Payload keys of a queued ending.
  static const endedAtKey = 'endedAt';
  static const reasonKey = 'reason';

  /// Payload keys of a queued start.
  static const startedAtKey = 'startedAt';
  static const visitIdKey = 'visitId';

  /// Payload key of a queued charge day.
  static const chargeOnKey = 'chargeOn';

  @override
  Stream<List<CustomerRental>> watchActiveRentals(String customerId) {
    final query =
        _db.select(_db.customerRentalTable).join([
            innerJoin(
              _db.productTable,
              _db.productTable.productId.equalsExp(
                _db.customerRentalTable.productId,
              ),
            ),
          ])
          ..where(
            _db.customerRentalTable.customerId.equals(customerId) &
                _db.customerRentalTable.enabled.equals(true),
          )
          ..orderBy([OrderingTerm.asc(_db.customerRentalTable.startedOn)]);
    return query.watch().map(
      (rows) => [
        for (final row in rows)
          _toRental(
            row.readTable(_db.customerRentalTable),
            row.readTable(_db.productTable).name,
          ),
      ],
    );
  }

  static CustomerRental _toRental(CustomerRentalTableData r, String name) =>
      CustomerRental(
        id: r.rentalId,
        customerId: r.customerId,
        productId: r.productId,
        productName: name,
        startedOn: r.startedOn,
        nextChargeOn: r.nextChargeOn,
        fee: r.fee,
        chargeDay: r.chargeDay,
        lastCharges: decodeCharges(r.lastCharges),
        quantity: r.quantity,
        unitFee: r.unitFee,
      );

  /// The stored last charges; an empty list when absent or unreadable.
  static List<RentalCharge> decodeCharges(String? json) {
    if (json == null || json.isEmpty) return const [];
    try {
      final list = jsonDecode(json);
      if (list is! List) return const [];
      return [
        for (final c in list)
          if (c is Map && c['period_start'] != null && c['amount'] is int)
            RentalCharge(
              periodStart: '${c['period_start']}'.substring(0, 10),
              amount: c['amount'] as int,
            ),
      ];
    } on FormatException {
      return const [];
    }
  }

  /// [charges] as stored: whole pesos.
  static String encodeCharges(List<RentalCharge> charges) => jsonEncode([
    for (final c in charges)
      {'period_start': c.periodStart, 'amount': c.amount},
  ]);

  @override
  Stream<List<UnitsInFavor>> watchUnitsInFavor(String customerId) =>
      _credits.watch(customerId);

  @override
  Stream<Map<String, int>> watchActiveRentalUnits() => _db
      .customSelect(
        'SELECT r.customer_id AS customer_id, '
        '(SELECT COALESCE(SUM(c.balance), 0) FROM customer_product_credits c '
        'WHERE c.customer_id = r.customer_id) AS units '
        'FROM customer_rentals r WHERE r.enabled = 1 '
        'GROUP BY r.customer_id',
        readsFrom: {_db.customerRentalTable, _db.customerProductCreditTable},
      )
      .watch()
      .map(
        (rows) => {
          for (final row in rows)
            row.read<String>('customer_id'): row.read<int>('units'),
        },
      );

  @override
  Future<CustomerRental?> findRental(String rentalId) async {
    final row =
        await (_db.select(_db.customerRentalTable).join([
              innerJoin(
                _db.productTable,
                _db.productTable.productId.equalsExp(
                  _db.customerRentalTable.productId,
                ),
              ),
            ])..where(_db.customerRentalTable.rentalId.equals(rentalId)))
            .getSingleOrNull();
    return row == null
        ? null
        : _toRental(
            row.readTable(_db.customerRentalTable),
            row.readTable(_db.productTable).name,
          );
  }

  @override
  Future<String?> rentalContainerType(String rentalId) async {
    final row =
        await (_db.select(_db.customerRentalTable).join([
              innerJoin(
                _db.productTable,
                _db.productTable.productId.equalsExp(
                  _db.customerRentalTable.productId,
                ),
              ),
              innerJoin(
                _db.containerTypeTable,
                _db.containerTypeTable.id.equalsExp(
                  _db.productTable.containerTypeId,
                ),
              ),
            ])..where(_db.customerRentalTable.rentalId.equals(rentalId)))
            .getSingleOrNull();
    return row?.readTable(_db.containerTypeTable).code;
  }

  @override
  Future<Set<String>> lentContainerTypes(String customerId) async =>
      _lentTypes(await _lentContainerTypesQuery(customerId).get());

  @override
  Stream<Set<String>> watchLentContainerTypes(String customerId) =>
      _lentContainerTypesQuery(customerId).watch().map(_lentTypes);

  static Set<String> _lentTypes(List<QueryRow> rows) => {
    for (final row in rows) row.read<String>('code'),
  };

  Selectable<QueryRow> _lentContainerTypesQuery(String customerId) =>
      _db.customSelect(
        'SELECT DISTINCT t.code AS code FROM customer_rentals r '
        'JOIN products p ON p.product_id = r.product_id '
        'JOIN container_types t ON t.id = p.container_type_id '
        'WHERE r.customer_id = ?1 AND r.enabled = 1',
        variables: [Variable.withString(customerId)],
        readsFrom: {
          _db.customerRentalTable,
          _db.productTable,
          _db.containerTypeTable,
        },
      );

  @override
  Future<void> endRental(
    String rentalId, {
    required String reason,
    required DateTime at,
    String? visitId,
  }) async {
    final rental = await (_db.select(
      _db.customerRentalTable,
    )..where((t) => t.rentalId.equals(rentalId))).getSingleOrNull();
    if (rental == null || !rental.enabled) {
      throw const NotFoundFailure('alquiler activo');
    }
    await (_db.update(
      _db.customerRentalTable,
    )..where((t) => t.rentalId.equals(rentalId))).write(
      CustomerRentalTableCompanion(
        enabled: const Value(false),
        endedAt: Value(at),
        endReason: Value(reason),
        lastModifiedDate: Value(DateTime.now()),
      ),
    );
    await _queue.enqueue(
      entity: PendingEntity.customerRentalEnding,
      entityId: rentalId,
      action: PendingAction.insert,
      payload: {
        endedAtKey: at.toUtc().toIso8601String(),
        reasonKey: reason,
        // Only from a visit, so an ending from the profile stays as before.
        visitIdKey: ?visitId,
      },
    );
  }

  /// Takes back an ending the server refused: the subscription is active
  /// again, as before the driver ended it, and the dispenser return the
  /// ending carried (S13) goes too, since the server kept nothing of it; a
  /// return queued on its own stays. Nothing is queued.
  Future<void> undoEnding(String rentalId) async {
    await _dropCarried((t) => t.rentalEndingId.equals(rentalId));
    await (_db.update(
      _db.customerRentalTable,
    )..where((t) => t.rentalId.equals(rentalId))).write(
      CustomerRentalTableCompanion(
        enabled: const Value(true),
        endedAt: const Value(null),
        endReason: const Value(null),
        lastModifiedDate: Value(DateTime.now()),
      ),
    );
  }

  /// Deletes the movements a refused start, ending or quantity change
  /// carried and takes them out of custody: none of them reached the
  /// server.
  Future<void> _dropCarried(
    Expression<bool> Function($ContainerMovementTableTable t) carried,
  ) async {
    final movements = await (_db.select(
      _db.containerMovementTable,
    )..where(carried)).get();
    for (final m in movements) {
      await _custody.post(
        m.customerId,
        m.containerType,
        m.returnedQuantity - m.deliveredQuantity,
      );
    }
    await (_db.delete(_db.containerMovementTable)..where(carried)).go();
  }

  @override
  Stream<List<RentalOffer>> watchRentalOffers() {
    final changes = _db
        .customSelect(
          'SELECT 1',
          readsFrom: {
            _db.productTable,
            _db.productInclusionTable,
            _db.containerTypeTable,
          },
        )
        .watch();
    return changes.asyncMap((_) async {
      final products =
          await (_db.select(_db.productTable)
                ..where((t) => t.enabled.equals(true) & t.isRental.equals(true))
                ..orderBy([(t) => OrderingTerm.asc(t.name)]))
              .get();
      return [for (final p in products) await _offerOf(p)];
    });
  }

  @override
  Future<RentalOffer?> findOffer(String productId) async {
    final product =
        await (_db.select(_db.productTable)..where(
              (t) =>
                  t.productId.equals(productId) &
                  t.enabled.equals(true) &
                  t.isRental.equals(true),
            ))
            .getSingleOrNull();
    return product == null ? null : _offerOf(product);
  }

  Future<RentalOffer> _offerOf(ProductTableData product) async {
    final type = product.containerTypeId == null
        ? null
        : await (_db.select(_db.containerTypeTable)
                ..where((t) => t.id.equals(product.containerTypeId!)))
              .getSingleOrNull();
    final inclusion = await _inclusionOf(product.productId);
    final included = inclusion == null
        ? null
        : await (_db.select(_db.productTable)
                ..where((t) => t.productId.equals(inclusion.includedProductId)))
              .getSingleOrNull();
    final includedTypeId = included?.containerTypeId;
    final includedType = includedTypeId == null
        ? null
        : await (_db.select(
            _db.containerTypeTable,
          )..where((t) => t.id.equals(includedTypeId))).getSingleOrNull();
    return RentalOffer(
      productId: product.productId,
      productName: product.name,
      containerType: type?.code,
      includedProductId: included?.productId,
      includedProductName: included?.name,
      includedContainerType: includedType?.code,
      includedQuantity: included == null ? 0 : inclusion!.quantity,
    );
  }

  Future<ProductInclusionTableData?> _inclusionOf(String productId) async {
    final rows =
        await (_db.select(_db.productInclusionTable)
              ..where(
                (t) => t.productId.equals(productId) & t.enabled.equals(true),
              )
              ..limit(1))
            .get();
    return rows.isEmpty ? null : rows.first;
  }

  @override
  Future<bool> hasActiveRental(String customerId, String productId) async {
    final rows =
        await (_db.select(_db.customerRentalTable)
              ..where(
                (t) =>
                    t.customerId.equals(customerId) &
                    t.productId.equals(productId) &
                    t.enabled.equals(true),
              )
              ..limit(1))
            .get();
    return rows.isNotEmpty;
  }

  @override
  Future<String> startRental({
    required String customerId,
    required String productId,
    required String startedOn,
    required String nextChargeOn,
    required DateTime at,
    String? visitId,
    int? firstFee,
    int quantity = 1,
    int? unitFee,
  }) async {
    final rental = await _db
        .into(_db.customerRentalTable)
        .insertReturning(
          CustomerRentalTableCompanion.insert(
            customerId: customerId,
            productId: productId,
            startedOn: Value(startedOn),
            nextChargeOn: Value(nextChargeOn),
            activatedAt: Value(at),
            fee: Value(firstFee),
            quantity: Value(quantity),
            unitFee: Value(unitFee),
          ),
        );
    // Counted in the account's pending delta while the start is unsent.
    if (firstFee != null) await _account.post(customerId, firstFee);
    final inclusion = await _inclusionOf(productId);
    if (inclusion != null) {
      await _credits.post(
        customerId,
        inclusion.includedProductId,
        inclusion.quantity * quantity,
      );
    }
    await _queue.enqueue(
      entity: PendingEntity.customerRentalStart,
      entityId: rental.rentalId,
      action: PendingAction.insert,
      payload: {
        startedAtKey: at.toUtc().toIso8601String(),
        visitIdKey: visitId,
      },
    );
    return rental.rentalId;
  }

  /// Takes back a start the server refused: the local rental goes, and so
  /// do the units its inclusion credited, the first fee charged to the
  /// account and the dispenser delivery the start carried (S13), since the
  /// server kept nothing of it. Nothing is queued; a dispenser delivery
  /// queued on its own, the sale of the bidones and a payment of the fee
  /// are normal records of their own.
  Future<void> undoStart(String rentalId) async {
    final rental = await (_db.select(
      _db.customerRentalTable,
    )..where((t) => t.rentalId.equals(rentalId))).getSingleOrNull();
    if (rental == null || rental.serverId != null) return;
    await _dropCarried((t) => t.rentalStartId.equals(rentalId));
    final inclusion = await _inclusionOf(rental.productId);
    if (inclusion != null) {
      await _credits.post(
        rental.customerId,
        inclusion.includedProductId,
        -inclusion.quantity * rental.quantity,
      );
    }
    if (rental.fee case final fee?) {
      await _account.post(rental.customerId, -fee);
    }
    await (_db.delete(
      _db.customerRentalTable,
    )..where((t) => t.rentalId.equals(rentalId))).go();
  }

  @override
  Future<String> changeRentalQuantity(
    String rentalId, {
    required int quantity,
    required int dispensersMoved,
    required DateTime at,
    String? visitId,
  }) async {
    final rental = await (_db.select(
      _db.customerRentalTable,
    )..where((t) => t.rentalId.equals(rentalId))).getSingleOrNull();
    if (rental == null || !rental.enabled) {
      throw const NotFoundFailure('alquiler activo');
    }
    final change = await _db
        .into(_db.customerRentalQuantityChangeTable)
        .insertReturning(
          CustomerRentalQuantityChangeTableCompanion.insert(
            rentalId: rentalId,
            customerId: rental.customerId,
            productId: rental.productId,
            previousQuantity: rental.quantity,
            quantity: quantity,
            dispensersMoved: Value(dispensersMoved),
            changedAt: at,
            visitId: Value(visitId),
          ),
        );
    await (_db.update(
      _db.customerRentalTable,
    )..where((t) => t.rentalId.equals(rentalId))).write(
      CustomerRentalTableCompanion(
        quantity: Value(quantity),
        fee: _monthlyFee(rental, quantity),
        lastModifiedDate: Value(DateTime.now()),
      ),
    );
    await _queue.enqueue(
      entity: PendingEntity.customerRentalQuantityChange,
      entityId: change.changeId,
      action: PendingAction.insert,
    );
    return change.changeId;
  }

  /// The monthly fee of [rental] covering [quantity] dispensers, as the
  /// server sends it (its fee of one × the quantity, S15), for a rental the
  /// server knows; a start not sent yet keeps its fee, which is the first
  /// charge its pending start adds to the account, and so does a rental
  /// without a known fee of one.
  static Value<int?> _monthlyFee(CustomerRentalTableData rental, int quantity) {
    final unitFee = rental.unitFee;
    if (rental.serverId == null || unitFee == null) return const Value.absent();
    return Value(unitFee * quantity);
  }

  /// Takes back a quantity change the server refused: the rental covers
  /// what it covered before, and the dispensers the change moved go too,
  /// since the server kept nothing of it. Nothing is queued.
  Future<void> undoQuantityChange(String changeId) async {
    final change = await (_db.select(
      _db.customerRentalQuantityChangeTable,
    )..where((t) => t.changeId.equals(changeId))).getSingleOrNull();
    if (change == null) return;
    await _dropCarried((t) => t.rentalQuantityChangeId.equals(changeId));
    final rental = await (_db.select(
      _db.customerRentalTable,
    )..where((t) => t.rentalId.equals(change.rentalId))).getSingleOrNull();
    if (rental == null) return;
    await (_db.update(
      _db.customerRentalTable,
    )..where((t) => t.rentalId.equals(change.rentalId))).write(
      CustomerRentalTableCompanion(
        quantity: Value(change.previousQuantity),
        fee: _monthlyFee(rental, change.previousQuantity),
        lastModifiedDate: Value(DateTime.now()),
      ),
    );
    await (_db.update(
      _db.customerRentalQuantityChangeTable,
    )..where((t) => t.changeId.equals(changeId))).write(
      CustomerRentalQuantityChangeTableCompanion(
        enabled: const Value(false),
        lastModifiedDate: Value(DateTime.now()),
      ),
    );
  }

  @override
  Future<void> scheduleRental(
    String rentalId, {
    required String chargeOn,
    required String nextChargeOn,
  }) async {
    final rental = await (_db.select(
      _db.customerRentalTable,
    )..where((t) => t.rentalId.equals(rentalId))).getSingleOrNull();
    if (rental == null || !rental.enabled) {
      throw const NotFoundFailure('alquiler activo');
    }
    if (rental.nextChargeOn != null) {
      throw const ValidationFailure(alreadyScheduled);
    }
    await (_db.update(
      _db.customerRentalTable,
    )..where((t) => t.rentalId.equals(rentalId))).write(
      CustomerRentalTableCompanion(
        chargeDay: Value(DateTime.parse(chargeOn).day),
        nextChargeOn: Value(nextChargeOn),
        lastModifiedDate: Value(DateTime.now()),
      ),
    );
    await _queue.enqueue(
      entity: PendingEntity.customerRentalSchedule,
      entityId: rentalId,
      action: PendingAction.insert,
      payload: {chargeOnKey: chargeOn},
    );
  }

  /// The server's own wording for a rental that already has a charge day.
  static const alreadyScheduled = 'El alquiler ya tiene día de cobro.';

  /// Takes back a charge day the server refused: the rental is undated
  /// again, as before the driver loaded it. Nothing is queued.
  Future<void> undoSchedule(String rentalId) async {
    await (_db.update(
      _db.customerRentalTable,
    )..where((t) => t.rentalId.equals(rentalId))).write(
      CustomerRentalTableCompanion(
        chargeDay: const Value(null),
        nextChargeOn: const Value(null),
        lastModifiedDate: Value(DateTime.now()),
      ),
    );
  }
}
