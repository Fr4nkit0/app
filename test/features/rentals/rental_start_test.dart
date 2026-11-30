import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/presentation/rejection_message.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/usecases/register_debt_payment.usecase.dart';
import 'package:app/features/products/data/repositories/drift.product.repository.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/data/repositories/drift_rental_delivery.repository.dart';
import 'package:app/features/rentals/domain/usecases/cancel_rental_delivery.usecase.dart';
import 'package:app/features/rentals/domain/usecases/register_rental_delivery.usecase.dart';
import 'package:app/features/rentals/domain/rental_dates.dart';
import 'package:app/features/rentals/domain/usecases/schedule_rental.usecase.dart';
import 'package:app/features/rentals/domain/usecases/start_rental.usecase.dart';
import 'package:app/features/sales/data/repositories/drift.sale.repository.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/push/customer_rental_schedule_pusher.dart';
import 'package:app/features/sync/push/container_movement_pusher.dart';
import 'package:app/features/sync/push/customer_rental_start_pusher.dart';
import 'package:app/features/sync/push/entity_pusher.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';

import '../../support/fake_http_adapter.dart';

/// Starting a rental from the app and loading its charge day (S17 a, b).
void main() {
  group('sameDayNextMonth', () {
    test('keeps the day, clamped to the end of the month', () {
      expect(sameDayNextMonth(DateTime(2026, 11, 28)), '2026-12-28');
      expect(sameDayNextMonth(DateTime(2026, 12, 15)), '2027-01-15');
      expect(sameDayNextMonth(DateTime(2026, 1, 31)), '2026-02-28');
      expect(sameDayNextMonth(DateTime(2028, 1, 31)), '2028-02-29');
      expect(sameDayNextMonth(DateTime(2026, 3, 31)), '2026-04-30');
    });
  });

  group('nextChargeFrom', () {
    test('a future charge day is the next charge', () {
      expect(
        nextChargeFrom('2026-12-05', DateTime(2026, 11, 28)),
        '2026-12-05',
      );
    });

    test('today or a past day is charged now: the next one is a month '
        'later, clamped', () {
      expect(
        nextChargeFrom('2026-11-28', DateTime(2026, 11, 28)),
        '2026-12-28',
      );
      expect(
        nextChargeFrom('2026-10-31', DateTime(2026, 11, 28)),
        '2026-11-30',
      );
    });
  });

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

  Future<List<PendingChange>> pending() =>
      DriftPendingChangeRepository(db).getPending();

  Future<List<PendingChange>> movementChanges() async => [
    for (final c in await pending())
      if (c.entity == PendingEntity.containerMovement) c,
  ];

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

  Future<RentalStartResult> start({
    int bidones = 3,
    bool dispenser = true,
    String? visitId,
    Map<String, int> returns = const {},
  }) => startUseCase().execute(
    customer: customer,
    productId: 'rental',
    dispensersDelivered: dispenser ? 1 : 0,
    bidones: bidones,
    visitId: visitId,
    returns: returns,
  );

  Future<int> unitsOfWater() async =>
      (await db.select(db.customerProductCreditTable).getSingle()).balance;

  group('starting a rental', () {
    test('creates the active rental, the dispenser delivery, credits the '
        'included bidones and leaves some with a prepaid sale', () async {
      await start();

      final rental = await db.select(db.customerRentalTable).getSingle();
      expect(rental.customerId, 'c-1');
      expect(rental.productId, 'rental');
      expect(rental.enabled, isTrue);
      expect(rental.startedOn, '2026-11-28');
      expect(rental.nextChargeOn, '2026-12-28');
      expect(rental.serverId, isNull);

      final movements = await db.select(db.containerMovementTable).get();
      final dispenser = movements.singleWhere(
        (m) => m.containerType == 'FRIO_Y_CALOR',
      );
      expect(dispenser.deliveredQuantity, 1);
      expect(dispenser.returnedQuantity, 0);
      expect(dispenser.saleId, isNull);

      final sale = await db.select(db.saleTable).getSingle();
      expect(sale.customerId, 'c-1');
      expect(sale.totalAmount, 0);
      final line = await db.select(db.saleItemTable).getSingle();
      expect(line.productId, 'water');
      expect(line.quantity, 3);
      expect(line.prepaidQuantity, 3);
      expect(line.unitPrice, 6500);
      final bidones = movements.singleWhere(
        (m) => m.containerType == 'BIDON_20L',
      );
      expect(bidones.deliveredQuantity, 3);
      expect(bidones.saleId, sale.saleId);
      expect(await db.select(db.paymentTable).get(), isEmpty);

      // 4 included first, then the sale takes 3.
      expect(await unitsOfWater(), 1);
      final water = await (db.select(
        db.productTable,
      )..where((t) => t.productId.equals('water'))).getSingle();
      expect(water.stock, 7);

      final entities = [for (final c in await pending()) c.entity];
      expect(entities.first, PendingEntity.customerRentalStart);
      expect(
        entities,
        containsAll([PendingEntity.containerMovement, PendingEntity.sale]),
      );
    });

    test('with rental deliveries on, the bidones left are a rental delivery '
        'instead of a \$0 sale (S1)', () async {
      await StartRentalUseCase(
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
      ).execute(
        customer: customer,
        productId: 'rental',
        dispensersDelivered: 1,
        bidones: 3,
        visitId: 'stop-1',
      );

      expect(await db.select(db.saleTable).get(), isEmpty);
      expect(await db.select(db.saleItemTable).get(), isEmpty);
      final delivery = await db.select(db.rentalDeliveryTable).getSingle();
      expect(delivery.customerId, 'c-1');
      expect(delivery.visitId, 'stop-1');
      expect(delivery.deliveryDate, now);
      final line = await db.select(db.rentalDeliveryLineTable).getSingle();
      expect((line.productId, line.quantity), ('water', 3));
      final bidones = (await db.select(db.containerMovementTable).get())
          .singleWhere((m) => m.containerType == 'BIDON_20L');
      expect(bidones.deliveredQuantity, 3);
      expect(bidones.rentalDeliveryId, delivery.rentalDeliveryId);
      expect(bidones.saleId, isNull);
      // 4 included first, then the delivery takes 3.
      expect(await unitsOfWater(), 1);
      final water = await (db.select(
        db.productTable,
      )..where((t) => t.productId.equals('water'))).getSingle();
      expect(water.stock, 7);
      final entities = [for (final c in await pending()) c.entity];
      expect(entities.first, PendingEntity.customerRentalStart);
      expect(entities, contains(PendingEntity.rentalDelivery));
      expect(entities, isNot(contains(PendingEntity.sale)));
    });

    test('0 bidones leaves no sale and all included units in favor', () async {
      await start(bidones: 0);

      expect(await db.select(db.saleTable).get(), isEmpty);
      expect(await unitsOfWater(), 4);
    });

    test('holding a dispenser already, no delivery of it is recorded '
        '(S12 a)', () async {
      await db
          .into(db.customerContainerBalanceTable)
          .insert(
            CustomerContainerBalanceTableCompanion.insert(
              customerId: 'c-1',
              containerType: 'FRIO_Y_CALOR',
              quantity: const drift.Value(1),
            ),
          );
      await start(bidones: 0, dispenser: false);

      expect(await db.select(db.containerMovementTable).get(), isEmpty);
      expect(await db.select(db.customerRentalTable).get(), hasLength(1));
    });

    test('more bidones than included is refused and writes nothing', () async {
      await expectLater(start(bidones: 5), throwsA(isA<ValidationFailure>()));
      await expectLater(start(bidones: -1), throwsA(isA<ValidationFailure>()));

      expect(await db.select(db.customerRentalTable).get(), isEmpty);
      expect(await db.select(db.containerMovementTable).get(), isEmpty);
      expect(await db.select(db.customerProductCreditTable).get(), isEmpty);
      expect(await pending(), isEmpty);
    });

    test('a customer with an active rental of the product cannot start '
        'another', () async {
      await start(bidones: 0);
      await expectLater(start(bidones: 0), throwsA(isA<ValidationFailure>()));
      expect(await db.select(db.customerRentalTable).get(), hasLength(1));
    });
  });

  group('the rental offer (S11)', () {
    test('carries the container of its included bidones, the only one '
        'handed back at the start', () async {
      final repository = DriftRentalRepository(db);

      final watched = (await repository.watchRentalOffers().first).single;
      final found = await repository.findOffer('rental');

      for (final offer in [watched, found!]) {
        expect(offer.containerType, 'FRIO_Y_CALOR');
        expect(offer.includedProductId, 'water');
        expect(offer.includedContainerType, 'BIDON_20L');
      }
    });

    test('an included product without a container leaves it empty', () async {
      await (db.update(
        db.productTable,
      )..where((t) => t.productId.equals('water'))).write(
        const ProductTableCompanion(containerTypeId: drift.Value(null)),
      );

      final offer = await DriftRentalRepository(db).findOffer('rental');

      expect(offer!.includedProductId, 'water');
      expect(offer.includedContainerType, isNull);
    });
  });

  group('containers handed back at the start (S6 a)', () {
    Future<void> holds(String code, int quantity) => db
        .into(db.customerContainerBalanceTable)
        .insert(
          CustomerContainerBalanceTableCompanion.insert(
            customerId: 'c-1',
            containerType: code,
            quantity: drift.Value(quantity),
          ),
        );

    Future<int> custodyOf(String code) async =>
        (await (db.select(db.customerContainerBalanceTable)..where(
                  (t) =>
                      t.customerId.equals('c-1') & t.containerType.equals(code),
                ))
                .getSingle())
            .quantity;

    test(
      'a returned type the start delivers goes on its movement; another '
      'gets its own movement with nothing delivered; custody is net',
      () async {
        await holds('BIDON_20L', 3);
        await holds(ContainerType.skeletonCode, 1);

        await start(
          bidones: 4,
          visitId: 'stop-1',
          returns: {'BIDON_20L': 2, ContainerType.skeletonCode: 1},
        );

        final movements = await db.select(db.containerMovementTable).get();
        expect(movements, hasLength(3));
        final bidones = movements.singleWhere(
          (m) => m.containerType == 'BIDON_20L',
        );
        expect((bidones.deliveredQuantity, bidones.returnedQuantity), (4, 2));
        expect(bidones.visitId, 'stop-1');
        expect(bidones.saleId, isNotNull);
        final skeleton = movements.singleWhere(
          (m) => m.containerType == ContainerType.skeletonCode,
        );
        expect((skeleton.deliveredQuantity, skeleton.returnedQuantity), (0, 1));
        expect(skeleton.visitId, 'stop-1');
        expect(skeleton.saleId, isNull);
        expect(skeleton.routeId, isNull);
        final dispenser = movements.singleWhere(
          (m) => m.containerType == 'FRIO_Y_CALOR',
        );
        expect(
          (dispenser.deliveredQuantity, dispenser.returnedQuantity),
          (1, 0),
        );

        expect(await custodyOf('BIDON_20L'), 5);
        expect(await custodyOf(ContainerType.skeletonCode), 0);
        expect(await custodyOf('FRIO_Y_CALOR'), 1);
        final queued = [
          for (final c in await pending())
            if (c.entity == PendingEntity.containerMovement) c.entityId,
        ];
        expect(
          queued,
          unorderedEquals([for (final m in movements) m.containerMovementId]),
        );
      },
    );

    test('holding a dispenser, none is delivered and a returned one goes '
        'alone; with no bidones left the returned bidones get their own '
        'movement', () async {
      await holds('BIDON_20L', 2);
      await holds('FRIO_Y_CALOR', 1);

      await start(
        bidones: 0,
        dispenser: false,
        returns: {'BIDON_20L': 2, 'FRIO_Y_CALOR': 1, 'SIFON': 0},
      );

      final movements = await db.select(db.containerMovementTable).get();
      expect(movements, hasLength(2));
      final dispenser = movements.singleWhere(
        (m) => m.containerType == 'FRIO_Y_CALOR',
      );
      expect((dispenser.deliveredQuantity, dispenser.returnedQuantity), (0, 1));
      final bidones = movements.singleWhere(
        (m) => m.containerType == 'BIDON_20L',
      );
      expect((bidones.deliveredQuantity, bidones.returnedQuantity), (0, 2));
      expect(await custodyOf('BIDON_20L'), 0);
      expect(await custodyOf('FRIO_Y_CALOR'), 0);
    });

    test('a negative return is refused and writes nothing', () async {
      await holds('BIDON_20L', 3);

      await expectLater(
        start(returns: {'BIDON_20L': -1}),
        throwsA(
          isA<ValidationFailure>().having(
            (f) => f.message,
            'message',
            StartRentalUseCase.negativeReturn,
          ),
        ),
      );

      expect(await db.select(db.customerRentalTable).get(), isEmpty);
      expect(await db.select(db.containerMovementTable).get(), isEmpty);
      expect(await db.select(db.saleTable).get(), isEmpty);
      expect(await db.select(db.customerProductCreditTable).get(), isEmpty);
      expect(await custodyOf('BIDON_20L'), 3);
      expect(await pending(), isEmpty);
    });
  });

  group('one container reference for the start (S10)', () {
    Future<void> holds(String code, int quantity) => db
        .into(db.customerContainerBalanceTable)
        .insert(
          CustomerContainerBalanceTableCompanion.insert(
            customerId: 'c-1',
            containerType: code,
            quantity: drift.Value(quantity),
          ),
        );

    StartRentalUseCase deliveriesUseCase() => StartRentalUseCase(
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
    );

    Future<RentalStartResult> startWithDeliveries({
      int bidones = 2,
      bool dispenser = true,
      String? visitId,
      Map<String, int> returns = const {},
    }) => deliveriesUseCase().execute(
      customer: customer,
      productId: 'rental',
      dispensersDelivered: dispenser ? 1 : 0,
      bidones: bidones,
      visitId: visitId,
      returns: returns,
    );

    test('with rental deliveries on and bidones left, the bidones and every '
        'return travel with the delivery; the dispenser stays with the '
        'rental start, unlinked', () async {
      await holds('BIDON_20L', 3);
      await holds(ContainerType.skeletonCode, 1);
      await holds('FRIO_Y_CALOR', 1);
      await db
          .into(db.containerTypeTable)
          .insert(
            ContainerTypeTableCompanion.insert(
              id: const drift.Value(7),
              code: ContainerType.skeletonCode,
            ),
          );

      // Holding a dispenser, the start delivers none (S12 a).
      await startWithDeliveries(
        dispenser: false,
        returns: {
          'BIDON_20L': 2,
          ContainerType.skeletonCode: 1,
          'FRIO_Y_CALOR': 1,
        },
      );

      final delivery = await db.select(db.rentalDeliveryTable).getSingle();
      final movements = await db.select(db.containerMovementTable).get();
      expect(movements, hasLength(3));
      final bidones = movements.singleWhere(
        (m) => m.containerType == 'BIDON_20L',
      );
      expect((bidones.deliveredQuantity, bidones.returnedQuantity), (2, 2));
      expect(bidones.rentalDeliveryId, delivery.rentalDeliveryId);
      final skeleton = movements.singleWhere(
        (m) => m.containerType == ContainerType.skeletonCode,
      );
      expect((skeleton.deliveredQuantity, skeleton.returnedQuantity), (0, 1));
      expect(skeleton.rentalDeliveryId, delivery.rentalDeliveryId);
      expect(skeleton.saleId, isNull);
      final dispenser = movements.singleWhere(
        (m) => m.containerType == 'FRIO_Y_CALOR',
      );
      expect((dispenser.deliveredQuantity, dispenser.returnedQuantity), (0, 1));
      expect(dispenser.rentalDeliveryId, isNull);
      expect(dispenser.saleId, isNull);

      // On the wire: the delivery's movements carry rental_delivery_uuid,
      // the dispenser carries no reference.
      final plan = await ContainerMovementPusher(
        db,
        today: () => now,
        rentalDeliveries: true,
      ).plan(await movementChanges());
      expect(plan.rejections, isEmpty);
      final bodies = [for (final r in plan.records) r.body];
      expect(bodies, hasLength(4));
      for (final body in bodies) {
        final isDispenser = body['container_type_id'] == 5;
        expect(
          body['rental_delivery_uuid'],
          isDispenser ? isNull : delivery.rentalDeliveryId,
          reason: '$body',
        );
        expect(body.containsKey('sale_uuid'), isFalse, reason: '$body');
      }
    });

    test('cancelling that delivery reverses the bidones and the returns, '
        'not the dispenser', () async {
      await holds('BIDON_20L', 3);
      await holds(ContainerType.skeletonCode, 1);

      await startWithDeliveries(
        returns: {'BIDON_20L': 2, ContainerType.skeletonCode: 1},
      );
      final delivery = await db.select(db.rentalDeliveryTable).getSingle();
      await CancelRentalDeliveryUseCase(
        repository: DriftRentalDeliveryRepository(db),
        inventory: DriftInventoryRepository(db),
        transaction: driftTransactionRunner(db),
        now: () => now,
      ).execute(delivery.rentalDeliveryId);

      Future<int> custodyOf(String code) async =>
          (await (db.select(db.customerContainerBalanceTable)..where(
                    (t) =>
                        t.customerId.equals('c-1') &
                        t.containerType.equals(code),
                  ))
                  .getSingle())
              .quantity;
      expect(await custodyOf('BIDON_20L'), 3);
      expect(await custodyOf(ContainerType.skeletonCode), 1);
      expect(await custodyOf('FRIO_Y_CALOR'), 1);
      final reversals = (await db.select(db.containerMovementTable).get())
          .where((m) => m.reversesMovementId != null);
      expect([
        for (final r in reversals) r.containerType,
      ], unorderedEquals(['BIDON_20L', ContainerType.skeletonCode]));
    });

    test('with rental deliveries on and 0 bidones there is no delivery: '
        'every movement stays with the visit, unlinked', () async {
      await holds('BIDON_20L', 2);
      await holds(ContainerType.skeletonCode, 1);

      await startWithDeliveries(
        bidones: 0,
        visitId: 'stop-1',
        returns: {'BIDON_20L': 2, ContainerType.skeletonCode: 1},
      );

      expect(await db.select(db.rentalDeliveryTable).get(), isEmpty);
      final movements = await db.select(db.containerMovementTable).get();
      expect(movements, hasLength(3));
      for (final m in movements) {
        expect(m.rentalDeliveryId, isNull, reason: m.containerType);
        expect(m.saleId, isNull, reason: m.containerType);
        expect(m.visitId, 'stop-1', reason: m.containerType);
      }
    });

    test('with rental deliveries off the start movements stay as before: '
        'the bidones with the \$0 sale, the rest unlinked', () async {
      await holds('BIDON_20L', 3);
      await holds(ContainerType.skeletonCode, 1);

      await start(
        bidones: 2,
        returns: {'BIDON_20L': 2, ContainerType.skeletonCode: 1},
      );

      final sale = await db.select(db.saleTable).getSingle();
      final movements = await db.select(db.containerMovementTable).get();
      expect(movements, hasLength(3));
      for (final m in movements) {
        expect(m.rentalDeliveryId, isNull, reason: m.containerType);
        expect(
          m.saleId,
          m.containerType == 'BIDON_20L' ? sale.saleId : isNull,
          reason: m.containerType,
        );
      }
      final plan = await ContainerMovementPusher(
        db,
        today: () => now,
        rentalDeliveries: false,
      ).plan(await movementChanges());
      for (final record in plan.records) {
        expect(
          record.body.containsKey('rental_delivery_uuid'),
          isFalse,
          reason: '${record.body}',
        );
      }
    });

    test('the start tells how many bidones it left and how many stay in '
        'favor', () async {
      final left = await startWithDeliveries(bidones: 3);
      expect((left.bidonesLeft, left.unitsInFavor), (3, 1));
    });

    test('units in favor the customer already held count in what stays in '
        'favor', () async {
      await db
          .into(db.customerProductCreditTable)
          .insert(
            CustomerProductCreditTableCompanion.insert(
              customerId: 'c-1',
              productId: 'water',
              balance: const drift.Value(2),
            ),
          );
      final result = await start(bidones: 0);
      expect((result.bidonesLeft, result.unitsInFavor), (0, 6));
    });
  });

  group('the start push', () {
    test('sends customer_rental_starts with started_at in UTC', () async {
      await start(bidones: 0);
      final change = (await pending()).firstWhere(
        (c) => c.entity == PendingEntity.customerRentalStart,
      );
      final plan = await CustomerRentalStartPusher(db).plan([change]);
      final record = plan.records.single;
      expect(record.body, {
        'uuid': record.uuid,
        'customer_id': 10,
        'product_id': 3,
        'started_at': now.toUtc().toIso8601String(),
      });
    });

    test('carries the visit uuid when started in a recorded visit', () async {
      await db
          .into(db.visitTable)
          .insert(
            VisitTableCompanion.insert(
              visitId: const drift.Value('v-1'),
              routeStopId: 'stop-1',
              customerId: 'c-1',
              visitType: 'delivery',
              arrived_at: now,
            ),
          );
      await start(bidones: 0, visitId: 'v-1');
      final change = (await pending()).firstWhere(
        (c) => c.entity == PendingEntity.customerRentalStart,
      );
      final plan = await CustomerRentalStartPusher(db).plan([change]);
      expect(plan.records.single.body['visit_uuid'], 'v-1');
    });

    test('goes before sales and container movements, only with the flag', () {
      final names = [
        for (final p in SyncEngine.defaultPushers(db, rentalSubscription: true))
          p.wireKey,
      ];
      final starts = names.indexOf('customer_rental_starts');
      expect(starts, isNonNegative);
      expect(starts, lessThan(names.indexOf('sales')));
      expect(starts, lessThan(names.indexOf('container_movements')));
      expect([
        for (final p in SyncEngine.defaultPushers(db)) p.wireKey,
      ], isNot(contains('customer_rental_starts')));
    });

    Future<void> answer(String status, {int? serverId, String? error}) async {
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
        ..httpClientAdapter = FakeHttpAdapter((options) {
          final body = Map<String, dynamic>.from(options.data as Map);
          final record = (body['customer_rental_starts'] as List).single as Map;
          return FakeHttpAdapter.json(200, {
            'data': {
              'customer_rental_starts': [
                {
                  'uuid': record['uuid'],
                  'status': status,
                  'server_id': serverId,
                  'error': ?error,
                },
              ],
            },
          });
        });
      await SyncEngine(
        dio: dio,
        db: db,
        sync: SyncService(dio, db),
        pushers: <EntityPusher>[CustomerRentalStartPusher(db)],
      ).push();
    }

    test('accepted, the rental keeps the server id', () async {
      await start(bidones: 0);
      await answer('accepted', serverId: 80);

      final rental = await db.select(db.customerRentalTable).getSingle();
      expect(rental.serverId, 80);
      expect(rental.enabled, isTrue);
    });

    for (final (error, shown) in [
      (
        'El cliente ya tiene un abono activo de ese producto.',
        'El cliente ya tiene un alquiler activo de ese producto.',
      ),
      (
        'El cliente ya tiene un alquiler activo de ese producto.',
        'El cliente ya tiene un alquiler activo de ese producto.',
      ),
      ('El alta tiene más de 3 días.', 'El alta tiene más de 3 días.'),
      ('El alta tiene fecha futura.', 'El alta tiene fecha futura.'),
    ]) {
      test('rejected with "$error", the local rental and its included units '
          'go away and the reason shows', () async {
        await start(bidones: 0);
        await answer('rejected', error: error);

        expect(await db.select(db.customerRentalTable).get(), isEmpty);
        expect(await unitsOfWater(), 0);
        // The dispenser delivery is a normal movement and stays.
        expect(await db.select(db.containerMovementTable).get(), hasLength(1));
        final change = (await db.select(db.pendingChangeTable).get())
            .singleWhere(
              (c) => c.entity == PendingEntity.customerRentalStart.wireName,
            );
        expect(change.status, PendingStatus.rejected.wireName);
        expect(rejectionMessage(change.rejectionReason!), shown);
      });
    }

    test('rejected, the bidones left with it stay as a sale the server '
        'reviews: the customer owes those units', () async {
      await start(bidones: 3);
      await answer('rejected', error: 'El alta tiene más de 3 días.');

      expect(await db.select(db.saleTable).get(), hasLength(1));
      expect(await unitsOfWater(), -3);
    });

    test('keeps the exact started_at it was created with, to the second, on '
        'every retry', () async {
      final later = DateTime(2026, 11, 28, 10, 30, 15, 789);
      await StartRentalUseCase(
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
        now: () => later,
      ).execute(
        customer: customer,
        productId: 'rental',
        dispensersDelivered: 1,
        bidones: 0,
      );
      final change = (await pending()).firstWhere(
        (c) => c.entity == PendingEntity.customerRentalStart,
      );
      final first = await CustomerRentalStartPusher(db).plan([change]);
      final again = await CustomerRentalStartPusher(db).plan([change]);
      final expected = DateTime(
        2026,
        11,
        28,
        10,
        30,
        15,
      ).toUtc().toIso8601String();
      expect(first.records.single.body['started_at'], expected);
      expect(again.records.single.body, first.records.single.body);
      final rental = await db.select(db.customerRentalTable).getSingle();
      expect(rental.activatedAt!.toUtc().toIso8601String(), expected);
    });
  });

  group('loading the charge day', () {
    Future<void> seedRental({String? next}) => db
        .into(db.customerRentalTable)
        .insert(
          CustomerRentalTableCompanion.insert(
            rentalId: const drift.Value('rent-1'),
            customerId: 'c-1',
            productId: 'rental',
            startedOn: drift.Value(next == null ? null : '2026-11-05'),
            nextChargeOn: drift.Value(next),
            serverId: const drift.Value(80),
          ),
        );

    ScheduleRentalUseCase scheduleUseCase() => ScheduleRentalUseCase(
      DriftRentalRepository(db),
      transaction: driftTransactionRunner(db),
      now: () => now,
    );

    test(
      'an undated rental gets the charge day locally and queues it',
      () async {
        await seedRental();
        await scheduleUseCase().execute(
          rentalId: 'rent-1',
          chargeOn: DateTime(2026, 12, 5),
        );

        final rental = await db.select(db.customerRentalTable).getSingle();
        expect(rental.chargeDay, 5);
        expect(rental.nextChargeOn, '2026-12-05');
        final change = (await pending()).single;
        expect(change.entity, PendingEntity.customerRentalSchedule);
        final plan = await CustomerRentalSchedulePusher(db).plan([change]);
        final record = plan.records.single;
        expect(record.body, {
          'uuid': record.uuid,
          'customer_id': 10,
          'product_id': 3,
          'charge_on': '2026-12-05',
        });
      },
    );

    test('a dated rental cannot load it', () async {
      await seedRental(next: '2026-12-05');
      await expectLater(
        scheduleUseCase().execute(
          rentalId: 'rent-1',
          chargeOn: DateTime(2026, 12, 9),
        ),
        throwsA(
          isA<ValidationFailure>().having(
            (f) => f.message,
            'message',
            'El alquiler ya tiene día de cobro.',
          ),
        ),
      );
      expect(await pending(), isEmpty);
    });

    test('goes last in the push, only with the flag', () {
      final names = [
        for (final p in SyncEngine.defaultPushers(db, rentalSubscription: true))
          p.wireKey,
      ];
      expect(names.last, 'customer_rental_schedules');
      expect([
        for (final p in SyncEngine.defaultPushers(db)) p.wireKey,
      ], isNot(contains('customer_rental_schedules')));
    });

    for (final (error, shown) in [
      (
        'El cliente no tiene un abono activo de ese producto.',
        'El cliente no tiene un alquiler activo de ese producto.',
      ),
      (
        'El cliente no tiene un alquiler activo de ese producto.',
        'El cliente no tiene un alquiler activo de ese producto.',
      ),
      (
        'El abono ya tiene fecha de cobro.',
        'El alquiler ya tiene día de cobro.',
      ),
      (
        'El alquiler ya tiene día de cobro.',
        'El alquiler ya tiene día de cobro.',
      ),
    ]) {
      test('rejected with "$error" it rolls back and shows "$shown"', () async {
        await seedRental();
        await scheduleUseCase().execute(
          rentalId: 'rent-1',
          chargeOn: DateTime(2026, 12, 5),
        );
        final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
          ..httpClientAdapter = FakeHttpAdapter((options) {
            final body = Map<String, dynamic>.from(options.data as Map);
            final record =
                (body['customer_rental_schedules'] as List).single as Map;
            return FakeHttpAdapter.json(200, {
              'data': {
                'customer_rental_schedules': [
                  {
                    'uuid': record['uuid'],
                    'status': 'rejected',
                    'server_id': null,
                    'error': error,
                  },
                ],
              },
            });
          });
        await SyncEngine(
          dio: dio,
          db: db,
          sync: SyncService(dio, db),
          pushers: <EntityPusher>[CustomerRentalSchedulePusher(db)],
        ).push();

        final rental = await db.select(db.customerRentalTable).getSingle();
        expect(rental.chargeDay, isNull);
        expect(rental.nextChargeOn, isNull);
        expect(rental.enabled, isTrue);
        final change = await db.select(db.pendingChangeTable).getSingle();
        expect(change.status, PendingStatus.rejected.wireName);
        expect(rejectionMessage(change.rejectionReason!), shown);
      });
    }
  });
}
