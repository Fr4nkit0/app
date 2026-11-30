import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/usecases/register_debt_payment.usecase.dart';
import 'package:app/features/products/data/repositories/drift.product.repository.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/data/repositories/drift_rental_delivery.repository.dart';
import 'package:app/features/rentals/domain/usecases/register_rental_delivery.usecase.dart';
import 'package:app/features/rentals/domain/usecases/start_rental.usecase.dart';
import 'package:app/features/sales/data/repositories/drift.sale.repository.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';
import 'package:app/features/rentals/domain/usecases/cancel_rental_delivery.usecase.dart';

/// A returned container of the dispenser's type never travels with the
/// rental delivery of the start, delivered dispenser or not (S6, S10).
void main() {
  final now = DateTime(2026, 11, 28, 10, 30);
  final customer = Customer(
    id: 'c-1',
    name: 'Kiosco',
    addresses: const [],
    preferences: const [],
  );

  Future<AppDatabase> seed() async {
    final db = AppDatabase(NativeDatabase.memory());
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-1'),
            name: 'Kiosco',
            serverId: const drift.Value(10),
          ),
        );
    for (final (id, code) in [
      (1, 'BIDON_20L'),
      (5, 'FRIO_Y_CALOR'),
      (7, 'ESQUELETO'),
    ]) {
      await db
          .into(db.containerTypeTable)
          .insert(
            ContainerTypeTableCompanion.insert(id: drift.Value(id), code: code),
          );
    }
    for (final (id, name, serverId, rental, type, price) in [
      ('water', 'Bidón 20L', 1, false, 1, 6500),
      ('rental', 'Alquiler', 3, true, 5, 43000),
    ]) {
      await db
          .into(db.productTable)
          .insert(
            ProductTableCompanion.insert(
              productId: drift.Value(id),
              name: name,
              price: price,
              stock: const drift.Value(10),
              isRental: drift.Value(rental),
              containerTypeId: drift.Value(type),
              serverId: drift.Value(serverId),
            ),
          );
    }
    await db
        .into(db.productInclusionTable)
        .insert(
          ProductInclusionTableCompanion.insert(
            productId: 'rental',
            includedProductId: 'water',
            quantity: 4,
            serverId: const drift.Value(50),
          ),
        );
    for (final (code, q) in [
      ('BIDON_20L', 3),
      ('ESQUELETO', 1),
      ('FRIO_Y_CALOR', 1),
    ]) {
      await db
          .into(db.customerContainerBalanceTable)
          .insert(
            CustomerContainerBalanceTableCompanion.insert(
              customerId: 'c-1',
              containerType: code,
              quantity: drift.Value(q),
            ),
          );
    }
    return db;
  }

  // Holding a dispenser, the start never delivers another (S12 a).
  for (final dispenserDelivered in [false]) {
    test('dispenser-type return stays unlinked from the start delivery '
        '(dispenserDelivered: $dispenserDelivered)', () async {
      final db = await seed();
      var n = 0;
      final useCase = StartRentalUseCase(
        DriftRentalRepository(db),
        inventory: DriftInventoryRepository(db),
        products: DriftProductRepository(db),
        registerSale: RegisterSaleUseCase(
          saleRepo: DriftSaleRepository(db),
          paymentRepo: DriftPaymentRepository(db),
          inventoryRepo: DriftInventoryRepository(db),
          transaction: driftTransactionRunner(db),
        ),
        registerPayment: RegisterDebtPaymentUseCase(
          paymentRepo: DriftPaymentRepository(db),
          transaction: driftTransactionRunner(db),
        ),
        registerDelivery: RegisterRentalDeliveryUseCase(
          repository: DriftRentalDeliveryRepository(db),
          inventory: DriftInventoryRepository(db),
          transaction: driftTransactionRunner(db),
        ),
        transaction: driftTransactionRunner(db),
        now: () => now,
        newId: () => 'id-${n++}',
      );
      Future<Map<String, int>> custody() async => {
        for (final b in await db.select(db.customerContainerBalanceTable).get())
          b.containerType: b.quantity,
      };
      await useCase.execute(
        customer: customer,
        productId: 'rental',
        dispensersDelivered: dispenserDelivered ? 1 : 0,
        bidones: 2,
        visitId: 'stop-1',
        returns: {'BIDON_20L': 1, 'FRIO_Y_CALOR': 1},
      );
      final dispenserAfterStart = (await custody())['FRIO_Y_CALOR'];
      expect(dispenserAfterStart, dispenserDelivered ? 1 : 0);
      final dispenserMovements = [
        for (final m in await db.select(db.containerMovementTable).get())
          if (m.containerType == 'FRIO_Y_CALOR') m,
      ];
      expect(dispenserMovements, hasLength(1));
      expect(dispenserMovements.single.returnedQuantity, 1);
      expect(dispenserMovements.single.rentalDeliveryId, isNull);
      expect(dispenserMovements.single.saleId, isNull);

      final delivery = await db.select(db.rentalDeliveryTable).getSingle();
      await CancelRentalDeliveryUseCase(
        repository: DriftRentalDeliveryRepository(db),
        inventory: DriftInventoryRepository(db),
        transaction: driftTransactionRunner(db),
        now: () => now,
      ).execute(delivery.rentalDeliveryId);

      expect(await custody(), {
        'BIDON_20L': 3,
        'ESQUELETO': 1,
        'FRIO_Y_CALOR': dispenserAfterStart,
      });
      final reversed = [
        for (final m in await db.select(db.containerMovementTable).get())
          if (m.reversesMovementId != null) m.containerType,
      ];
      expect(reversed, ['BIDON_20L']);
      await db.close();
    });
  }
}
