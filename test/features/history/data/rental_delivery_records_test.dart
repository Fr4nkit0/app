import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/history/data/repositories/history.repository.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/domain/models/history_entry_type.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/rentals/data/repositories/drift_rental_delivery.repository.dart';
import 'package:app/features/rentals/domain/models/rental_delivery.dart';
import 'package:app/features/rentals/domain/usecases/cancel_rental_delivery.usecase.dart';
import 'package:app/features/rentals/domain/usecases/register_rental_delivery.usecase.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';

/// Rental deliveries in the customer's records and in the sync history (S1).
void main() {
  late AppDatabase db;
  late DriftHistoryRepository sut;
  final at = DateTime(2026, 11, 29, 10);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    sut = DriftHistoryRepository(db);
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const Value('cus-1'),
            name: 'Sanatorio',
          ),
        );
    await db
        .into(db.productTable)
        .insert(
          ProductTableCompanion.insert(
            productId: const Value('p-1'),
            name: 'Agua 20L',
            price: 5200,
            stock: const Value(10),
          ),
        );
    await RegisterRentalDeliveryUseCase(
      repository: DriftRentalDeliveryRepository(db),
      inventory: DriftInventoryRepository(db),
      transaction: driftTransactionRunner(db),
    ).execute(
      RentalDelivery(
        id: 'del-1',
        customerId: 'cus-1',
        date: at,
        visitId: 'stop-1',
        lines: const [RentalDeliveryLine(productId: 'p-1', quantity: 3)],
      ),
      containerMovements: [
        ContainerMovement(
          id: 'mov-1',
          customerId: 'cus-1',
          containerType: 'B20',
          deliveredQuantity: 3,
          returnedQuantity: 0,
          createdAt: at,
          visitId: 'stop-1',
        ),
      ],
    );
  });
  tearDown(() => db.close());

  Future<void> cancel() => CancelRentalDeliveryUseCase(
    repository: DriftRentalDeliveryRepository(db),
    inventory: DriftInventoryRepository(db),
    transaction: driftTransactionRunner(db),
    now: () => at.add(const Duration(hours: 1)),
  ).execute('del-1');

  test('the delivery is its own record with its units and no amount or '
      'method', () async {
    final records = await sut.watchCustomerRecords('cus-1').first;

    final delivery = records.singleWhere((r) => r.id == 'del-1');
    expect(delivery.type, CustomerRecordType.rentalDelivery);
    expect(delivery.date, at);
    expect(delivery.amount, isNull);
    expect(delivery.saleMethod, isNull);
    expect(delivery.visitId, 'stop-1');
    expect(delivery.isCancelled, isFalse);
    expect(delivery.saleItems.single.productName, 'Agua 20L');
    expect(delivery.saleItems.single.quantity, 3);
    expect(records.where((r) => r.type == CustomerRecordType.sale), isEmpty);
  });

  test('a cancelled delivery and its containers are marked cancelled, '
      'without listing the reversals', () async {
    await cancel();

    final records = await sut.watchCustomerRecords('cus-1').first;

    expect(records.singleWhere((r) => r.id == 'del-1').isCancelled, isTrue);
    final movements = [
      for (final r in records)
        if (r.type == CustomerRecordType.containerMovement) r,
    ];
    expect(movements.single.id, 'mov-1');
    expect(movements.single.isCancelled, isTrue);
  });

  test('the sync history names the delivery and its cancellation', () async {
    await cancel();

    final entries = await sut.watchHistory().first;
    final descriptions = [for (final e in entries) e.description];
    expect(
      descriptions,
      containsAll(['Entrega de alquiler', 'Entrega de alquiler anulada']),
    );
    for (final e in entries) {
      expect(e.customerName, 'Sanatorio');
    }
    final delivery = entries.singleWhere(
      (e) => e.description == 'Entrega de alquiler',
    );
    expect(delivery.type, HistoryEntryType.delivery);
    expect(delivery.amount, isNull);
  });
  test('an off-route delivery the server rejected is not offered to cancel '
      '(the notice dismissed or not)', () async {
    await DriftRentalDeliveryRepository(db).saveDelivery(
      RentalDelivery(
        id: 'del-2',
        customerId: 'cus-1',
        date: at,
        lines: const [RentalDeliveryLine(productId: 'p-1', quantity: 1)],
      ),
    );
    Future<CustomerRecord> record() async =>
        (await sut.watchCustomerRecords('cus-1').first).singleWhere(
          (r) => r.id == 'del-2',
        );
    expect((await record()).isCancellableOn(at), isTrue);

    for (final status in [PendingStatus.rejected, PendingStatus.dismissed]) {
      await (db.update(db.pendingChangeTable)..where(
            (t) =>
                t.entity.equals(PendingEntity.rentalDelivery.wireName) &
                t.entityId.equals('del-2'),
          ))
          .write(
            PendingChangeTableCompanion(
              status: Value(status.wireName),
              rejectionReason: const Value('The customer is disabled.'),
            ),
          );

      final rejected = await record();
      expect(rejected.isRejected, isTrue, reason: status.wireName);
      expect(rejected.isCancellableOn(at), isFalse, reason: status.wireName);
    }
  });
}
