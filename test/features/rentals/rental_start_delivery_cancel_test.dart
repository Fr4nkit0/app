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

/// Probe: push bodies of a rental start (bidones + dispenser + returns),
/// written to OUT_FILE for a base/candidate diff.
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

  test(
    'PROBE cancel the start delivery: only linked movements reverse',
    () async {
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
      Future<int> units() async =>
          (await db.select(db.customerProductCreditTable).get()).fold<int>(
            0,
            (s, c) => s + c.balance,
          );
      Future<int> stock() async => (await (db.select(
        db.productTable,
      )..where((t) => t.productId.equals('water'))).getSingle()).stock;
      final before = await custody();
      await useCase.execute(
        customer: customer,
        productId: 'rental',
        // Holding a dispenser, the start delivers none (S12 a).
        dispenserDelivered: false,
        bidones: 2,
        visitId: 'stop-1',
        returns: {'BIDON_20L': 2, 'ESQUELETO': 1, 'FRIO_Y_CALOR': 1},
      );
      final afterStart = await custody();
      expect(afterStart, {'BIDON_20L': 3, 'ESQUELETO': 0, 'FRIO_Y_CALOR': 0});
      expect(await units(), 2);
      final stockAfterStart = await stock();
      final delivery = await db.select(db.rentalDeliveryTable).getSingle();
      await CancelRentalDeliveryUseCase(
        repository: DriftRentalDeliveryRepository(db),
        inventory: DriftInventoryRepository(db),
        transaction: driftTransactionRunner(db),
        now: () => now,
      ).execute(delivery.rentalDeliveryId);
      // Bidones and the skeleton return undone; the dispenser returned on
      // its own stays returned.
      expect(await custody(), {
        'BIDON_20L': before['BIDON_20L'],
        'ESQUELETO': before['ESQUELETO'],
        'FRIO_Y_CALOR': 0,
      });
      expect(await units(), 4);
      expect(await stock(), stockAfterStart + 2);
      final rental = await db.select(db.customerRentalTable).getSingle();
      expect(rental.enabled, isTrue);
      final reversed = [
        for (final m in await db.select(db.containerMovementTable).get())
          if (m.reversesMovementId != null) m.containerType,
      ];
      expect(reversed, unorderedEquals(['BIDON_20L', 'ESQUELETO']));
      await db.close();
    },
  );
}
