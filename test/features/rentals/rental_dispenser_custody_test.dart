import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/inventory/domain/return_locks.dart';
import 'package:app/features/inventory/domain/usecases/register_container_return.usecase.dart';
import 'package:app/features/inventory/presentation/providers/register_container_return_usecase_provider.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/usecases/register_debt_payment.usecase.dart';
import 'package:app/features/products/data/repositories/drift.product.repository.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/domain/models/rental_delivery.dart';
import 'package:app/features/rentals/domain/models/rental_end_reason.dart';
import 'package:app/features/rentals/domain/usecases/end_rental.usecase.dart';
import 'package:app/features/rentals/domain/usecases/start_rental.usecase.dart';
import 'package:app/features/rentals/presentation/providers/rental_delivery_providers.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/sales/data/repositories/drift.sale.repository.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';
import 'package:app/features/sales/presentation/providers/register_sale_usecase_provider.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';

/// The dispenser custody rules of a rental (S12): the start delivers it
/// unless the customer already holds one, it only comes back with the
/// ending, and an ending made in a visit is linked to it.
void main() {
  late AppDatabase db;
  final now = DateTime(2026, 11, 28, 10, 30);
  final customer = Customer(
    id: 'c-1',
    name: 'Kiosco',
    addresses: const [],
    preferences: const [],
  );

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-1'),
            name: 'Kiosco',
            serverId: const drift.Value(10),
          ),
        );
    for (final (id, code) in [(1, 'BIDON_20L'), (5, 'FRIO_Y_CALOR')]) {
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
  });
  tearDown(() => db.close());

  Future<void> hold(String code, int quantity) => db
      .into(db.customerContainerBalanceTable)
      .insert(
        CustomerContainerBalanceTableCompanion.insert(
          customerId: 'c-1',
          containerType: code,
          quantity: drift.Value(quantity),
        ),
      );

  Future<Map<String, int>> custody() async => {
    for (final b in await db.select(db.customerContainerBalanceTable).get())
      b.containerType: b.quantity,
  };

  Future<List<PendingChange>> pending() =>
      DriftPendingChangeRepository(db).getPending();

  StartRentalUseCase startUseCase() => StartRentalUseCase(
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
    transaction: driftTransactionRunner(db),
    now: () => now,
  );

  Future<RentalStartResult> start({required bool dispenser, int bidones = 0}) =>
      startUseCase().execute(
        customer: customer,
        productId: 'rental',
        dispensersDelivered: dispenser ? 1 : 0,
        bidones: bidones,
      );

  Future<void> seedActiveRental() => db
      .into(db.customerRentalTable)
      .insert(
        CustomerRentalTableCompanion.insert(
          rentalId: const drift.Value('rent-1'),
          customerId: 'c-1',
          productId: 'rental',
          startedOn: const drift.Value('2026-11-05'),
          nextChargeOn: const drift.Value('2026-12-05'),
          serverId: const drift.Value(80),
        ),
      );

  group('the start delivers the dispenser (S12 a)', () {
    test('without one in custody, a start that delivers none is refused '
        'and records nothing', () async {
      await expectLater(
        start(dispenser: false),
        throwsA(
          isA<ValidationFailure>().having(
            (f) => f.message,
            'message',
            StartRentalUseCase.dispenserRequired,
          ),
        ),
      );
      expect(await db.select(db.customerRentalTable).get(), isEmpty);
      expect(await db.select(db.containerMovementTable).get(), isEmpty);
      expect(await pending(), isEmpty);
      expect(await custody(), isEmpty);
    });

    test('without one in custody it delivers exactly 1', () async {
      await start(dispenser: true);

      final movement = (await db.select(db.containerMovementTable).get())
          .singleWhere((m) => m.containerType == 'FRIO_Y_CALOR');
      expect(movement.deliveredQuantity, 1);
      expect((await custody())['FRIO_Y_CALOR'], 1);
    });

    test('holding one already, a second dispenser is refused and nothing '
        'is recorded', () async {
      await hold('FRIO_Y_CALOR', 1);

      await expectLater(
        start(dispenser: true),
        throwsA(
          isA<ValidationFailure>().having(
            (f) => f.message,
            'message',
            StartRentalUseCase.dispenserAlreadyHeld,
          ),
        ),
      );
      expect(await db.select(db.customerRentalTable).get(), isEmpty);
      expect(await db.select(db.containerMovementTable).get(), isEmpty);
      expect(await pending(), isEmpty);
      expect(await custody(), {'FRIO_Y_CALOR': 1});
    });

    test('holding one already, the start delivers none and keeps the one '
        'in custody', () async {
      await hold('FRIO_Y_CALOR', 2);

      await start(dispenser: false);

      expect(
        (await db.select(db.customerRentalTable).getSingle()).enabled,
        isTrue,
      );
      expect(await db.select(db.containerMovementTable).get(), isEmpty);
      expect(await custody(), {'FRIO_Y_CALOR': 2});
    });
  });

  group('the dispenser only comes back with the ending (S12 b)', () {
    test('the repository lists the container types the active rentals '
        'lend, and none once ended', () async {
      final rentals = DriftRentalRepository(db);
      expect(await rentals.lentContainerTypes('c-1'), isEmpty);

      await seedActiveRental();
      expect(await rentals.lentContainerTypes('c-1'), {'FRIO_Y_CALOR'});
      expect(await rentals.watchLentContainerTypes('c-1').first, {
        'FRIO_Y_CALOR',
      });

      await rentals.endRental('rent-1', reason: 'Se mudó', at: now);
      expect(await rentals.lentContainerTypes('c-1'), isEmpty);
    });

    RegisterContainerReturnUseCase returnUseCase() =>
        RegisterContainerReturnUseCase(
          inventoryRepo: DriftInventoryRepository(db),
          transaction: driftTransactionRunner(db),
          lockedTypes: DriftRentalRepository(db).lentContainerTypes,
        );

    test('a loose return of the dispenser is refused while the rental is '
        'active; nothing is recorded, not even the other types', () async {
      await seedActiveRental();
      await hold('FRIO_Y_CALOR', 1);
      await hold('BIDON_20L', 2);

      await expectLater(
        returnUseCase().execute(
          customerId: 'c-1',
          returns: {'FRIO_Y_CALOR': 1, 'BIDON_20L': 1},
        ),
        throwsA(
          isA<ValidationFailure>().having(
            (f) => f.message,
            'message',
            lockedReturnMessage,
          ),
        ),
      );
      expect(await db.select(db.containerMovementTable).get(), isEmpty);
      expect(await pending(), isEmpty);
      expect(await custody(), {'FRIO_Y_CALOR': 1, 'BIDON_20L': 2});
    });

    test('other types still return, and a 0 of the dispenser is no '
        'return', () async {
      await seedActiveRental();
      await hold('BIDON_20L', 2);

      await returnUseCase().execute(
        customerId: 'c-1',
        returns: {'FRIO_Y_CALOR': 0, 'BIDON_20L': 1},
      );

      final movement = await db.select(db.containerMovementTable).getSingle();
      expect(movement.containerType, 'BIDON_20L');
      expect(movement.returnedQuantity, 1);
    });

    test('without an active rental the dispenser returns as any '
        'container', () async {
      await hold('FRIO_Y_CALOR', 1);

      await returnUseCase().execute(
        customerId: 'c-1',
        returns: {'FRIO_Y_CALOR': 1},
      );

      expect((await custody())['FRIO_Y_CALOR'], 0);
    });

    ProviderContainer providers() {
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          rentalSubscriptionEnabledProvider.overrideWithValue(true),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    const water = Product(
      id: 'water',
      name: 'Bidón 20L',
      unitLabel: '',
      price: 6500,
      containerType: 'BIDON_20L',
    );

    ContainerMovement movement(String code, {int returned = 1}) =>
        ContainerMovement(
          id: 'm-$code',
          customerId: 'c-1',
          containerType: code,
          deliveredQuantity: code == 'BIDON_20L' ? 1 : 0,
          returnedQuantity: returned,
          createdAt: now,
        );

    test('the return dialog use case of the app refuses it too', () async {
      await seedActiveRental();
      await hold('FRIO_Y_CALOR', 1);

      await expectLater(
        providers()
            .read(registerContainerReturnUseCaseProvider)
            .execute(customerId: 'c-1', returns: {'FRIO_Y_CALOR': 1}),
        throwsA(isA<ValidationFailure>()),
      );
      expect(await db.select(db.containerMovementTable).get(), isEmpty);
    });

    test("a sale returning the rental's dispenser is refused whole: no "
        'sale, no movement, custody unchanged', () async {
      await seedActiveRental();
      await hold('FRIO_Y_CALOR', 1);

      await expectLater(
        providers()
            .read(registerSaleUseCaseProvider)
            .execute(
              Sale(
                id: 'sale-1',
                customer: customer,
                items: const [SaleItem(product: water, quantity: 1)],
                total: 6500,
                paymentMethod: PaymentMethod.cash,
                date: now,
              ),
              containerMovements: [
                movement('BIDON_20L', returned: 0),
                movement('FRIO_Y_CALOR'),
              ],
            ),
        throwsA(
          isA<ValidationFailure>().having(
            (f) => f.message,
            'message',
            lockedReturnMessage,
          ),
        ),
      );
      expect(await db.select(db.saleTable).get(), isEmpty);
      expect(await db.select(db.containerMovementTable).get(), isEmpty);
      expect(await pending(), isEmpty);
      expect(await custody(), {'FRIO_Y_CALOR': 1});
    });

    test('a sale returning other containers is saved as before', () async {
      await seedActiveRental();

      await providers()
          .read(registerSaleUseCaseProvider)
          .execute(
            Sale(
              id: 'sale-1',
              customer: customer,
              items: const [SaleItem(product: water, quantity: 1)],
              total: 6500,
              paymentMethod: PaymentMethod.cash,
              date: now,
            ),
            containerMovements: [movement('BIDON_20L')],
          );

      expect(await db.select(db.saleTable).get(), hasLength(1));
      expect(await db.select(db.containerMovementTable).get(), hasLength(1));
    });

    test('a rental delivery from the sale returning the dispenser is '
        'refused whole', () async {
      await seedActiveRental();
      await hold('FRIO_Y_CALOR', 1);

      await expectLater(
        providers()
            .read(registerRentalDeliveryUseCaseProvider)
            .execute(
              RentalDelivery(
                id: 'rd-1',
                customerId: 'c-1',
                date: now,
                lines: const [
                  RentalDeliveryLine(productId: 'water', quantity: 1),
                ],
              ),
              containerMovements: [movement('FRIO_Y_CALOR')],
            ),
        throwsA(isA<ValidationFailure>()),
      );
      expect(await db.select(db.rentalDeliveryTable).get(), isEmpty);
      expect(await db.select(db.containerMovementTable).get(), isEmpty);
    });

    test(
      'the provider of the locked types follows the active rental',
      () async {
        final container = providers();
        final sub = container.listen(
          customerLentContainerTypesProvider('c-1'),
          (_, _) {},
        );
        addTearDown(sub.close);
        expect(
          await container.read(
            customerLentContainerTypesProvider('c-1').future,
          ),
          isEmpty,
        );
        await seedActiveRental();
        await pumpEventQueue();
        expect(
          container.read(customerLentContainerTypesProvider('c-1')).value,
          {'FRIO_Y_CALOR'},
        );
      },
    );
  });

  group('an ending made in a visit is linked to it (S12 d)', () {
    setUp(seedActiveRental);

    EndRentalUseCase endUseCase() => EndRentalUseCase(
      DriftRentalRepository(db),
      inventory: DriftInventoryRepository(db),
      transaction: driftTransactionRunner(db),
      now: () => now,
    );

    test('the dispenser return carries the visit and the ending keeps '
        'it', () async {
      await endUseCase().execute(
        rentalId: 'rent-1',
        reason: RentalEndReason.moved,
        dispensersReturned: 1,
        visitId: 'stop-1',
      );

      final movement = await db.select(db.containerMovementTable).getSingle();
      expect(movement.visitId, 'stop-1');
      expect(movement.returnedQuantity, 1);
      final ending = (await pending()).firstWhere(
        (c) => c.entity == PendingEntity.customerRentalEnding,
      );
      expect(ending.payload![DriftRentalRepository.visitIdKey], 'stop-1');
    });

    test('from the profile (no visit) the payload stays as before', () async {
      await endUseCase().execute(
        rentalId: 'rent-1',
        reason: RentalEndReason.moved,
        dispensersReturned: 1,
      );

      final movement = await db.select(db.containerMovementTable).getSingle();
      expect(movement.visitId, isNull);
      final ending = (await pending()).firstWhere(
        (c) => c.entity == PendingEntity.customerRentalEnding,
      );
      expect(ending.payload!.keys, {
        DriftRentalRepository.endedAtKey,
        DriftRentalRepository.reasonKey,
      });
    });
  });
}
