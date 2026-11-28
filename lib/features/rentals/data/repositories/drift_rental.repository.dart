import 'package:drift/drift.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/features/rentals/data/repositories/product_credits.dart';
import 'package:app/features/rentals/data/repositories/rental.repository.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/models/units_in_favor.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';

class DriftRentalRepository implements RentalRepository {
  DriftRentalRepository(this._db)
    : _queue = DriftPendingChangeRepository(_db),
      _credits = ProductCredits(_db);

  final AppDatabase _db;
  final PendingChangeRepository _queue;
  final ProductCredits _credits;

  /// Payload keys of a queued ending.
  static const endedAtKey = 'endedAt';
  static const reasonKey = 'reason';

  @override
  Stream<List<CustomerRental>> watchActiveRentals(String customerId) {
    final query = _db.select(_db.customerRentalTable).join([
      innerJoin(
        _db.productTable,
        _db.productTable.productId.equalsExp(_db.customerRentalTable.productId),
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
      );

  @override
  Stream<List<UnitsInFavor>> watchUnitsInFavor(String customerId) =>
      _credits.watch(customerId);

  @override
  Future<void> endRental(
    String rentalId, {
    required String reason,
    required DateTime at,
  }) async {
    final rental = await (_db.select(
      _db.customerRentalTable,
    )..where((t) => t.rentalId.equals(rentalId))).getSingleOrNull();
    if (rental == null || !rental.enabled) {
      throw const NotFoundFailure('abono activo');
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
      payload: {endedAtKey: at.toUtc().toIso8601String(), reasonKey: reason},
    );
  }

  /// Takes back an ending the server refused: the subscription is active
  /// again, as before the driver ended it. Nothing is queued.
  Future<void> undoEnding(String rentalId) async {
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
}
