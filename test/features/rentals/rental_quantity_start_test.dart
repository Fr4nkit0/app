import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/data/repositories/custody.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/payments/data/repositories/customer_account.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/payments/domain/usecases/register_debt_payment.usecase.dart';
import 'package:app/features/products/data/repositories/drift.product.repository.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/domain/usecases/start_rental.usecase.dart';
import 'package:app/features/sales/data/repositories/drift.sale.repository.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/pull/balance_applier.dart';
import 'package:app/features/sync/pull/container_movement_applier.dart';
import 'package:app/features/sync/push/customer_rental_start_pusher.dart';
import 'package:app/features/sync/push/entity_pusher.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';

import '../../support/fake_http_adapter.dart';
import '../sync/pull/pull_support.dart';

/// A rental start covering N dispensers (S14, S15): the first fee is the
/// unit price × N, the included bidones × N go in favor, and the start
/// delivers the dispensers the customer lacks (N − held), carried with it
/// (`quantity`, `dispensers_delivered`) behind RENTAL_DELIVERIES.
void main() {
  late AppDatabase db;
  final now = DateTime(2026, 11, 30, 10, 30);
  final customer = Customer(
    id: 'c-1',
    name: 'Kiosco',
    addresses: const [],
    preferences: const [],
  );
  const dispenser = 'FRIO_Y_CALOR';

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
    for (final (id, code) in [(1, 'BIDON_20L'), (5, dispenser)]) {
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
              stock: const drift.Value(50),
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
    await db
        .into(db.routeTable)
        .insert(
          RouteTableCompanion.insert(
            routeId: const drift.Value('r-1'),
            route_date: '2026-11-30',
            serverId: const drift.Value(40),
          ),
        );
    await db
        .into(db.routeStopTable)
        .insert(
          RouteStopTableCompanion.insert(
            routeStopId: const drift.Value('stop-1'),
            routeId: 'r-1',
            customerId: 'c-1',
            sequence: 1,
            scheduledAt: DateTime(2026, 11, 30),
          ),
        );
    await db
        .into(db.visitTable)
        .insert(
          VisitTableCompanion.insert(
            visitId: const drift.Value('v-1'),
            routeStopId: 'stop-1',
            customerId: 'c-1',
            visitType: 'delivery',
            arrived_at: now,
            serverId: const drift.Value(77),
          ),
        );
    await db
        .into(db.routeContainerLoadTable)
        .insert(
          RouteContainerLoadTableCompanion.insert(
            id: const drift.Value(1),
            routeId: 'r-1',
            containerType: dispenser,
            quantity: 5,
            type: 'load',
            loadedAt: DateTime(2026, 11, 30, 8),
          ),
        );
  });
  tearDown(() => db.close());

  StartRentalUseCase useCase({bool carry = true}) => StartRentalUseCase(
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
      now: () => now,
    ),
    carryDispenser: carry,
    transaction: driftTransactionRunner(db),
    now: () => now,
  );

  Future<RentalStartResult> start({
    int quantity = 3,
    required int delivered,
    int bidones = 0,
    PaymentSplit? feePayment,
    bool carry = true,
  }) => useCase(carry: carry).execute(
    customer: customer,
    productId: 'rental',
    quantity: quantity,
    dispensersDelivered: delivered,
    bidones: bidones,
    visitId: 'stop-1',
    feePayment: feePayment,
  );

  Future<void> hold(int quantity) =>
      Custody(db).post('c-1', dispenser, quantity);
  Future<int> custody() => Custody(db).quantityOf('c-1', dispenser);
  Future<int> balance() => CustomerAccount(db).balanceOf('c-1');
  Future<int?> truck() async => (await DriftInventoryRepository(
    db,
  ).watchTruckContainers(now, dispenser).first)?.remaining;
  Future<int> unitsInFavor() async =>
      (await DriftRentalRepository(db).watchUnitsInFavor('c-1').first)
          .where((u) => u.productId == 'water')
          .firstOrNull
          ?.units ??
      0;
  Future<List<PendingChange>> pending() =>
      DriftPendingChangeRepository(db).getPending();
  Future<List<PendingChange>> pendingOf(PendingEntity entity) async => [
    for (final c in await pending())
      if (c.entity == entity) c,
  ];
  Future<List<ContainerMovementTableData>> dispenserMovements() async => [
    for (final m in await db.select(db.containerMovementTable).get())
      if (m.containerType == dispenser) m,
  ];

  Future<Json> startBody({required bool flag}) async =>
      (await CustomerRentalStartPusher(
            db,
            today: () => now,
            rentalDeliveries: flag,
          ).plan(await pendingOf(PendingEntity.customerRentalStart)))
          .records
          .single
          .body;

  Future<void> answerStart(String status) async {
    final pusher = CustomerRentalStartPusher(
      db,
      today: () => now,
      rentalDeliveries: true,
    );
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
                'server_id': status == 'accepted' ? 80 : null,
                if (status == 'rejected')
                  'error': 'El alta tiene más de 3 días.',
              },
            ],
          },
        });
      });
    await SyncEngine(
      dio: dio,
      db: db,
      sync: SyncService(dio, db),
      pushers: <EntityPusher>[pusher],
    ).push();
  }

  Matcher failsWith(String message) => throwsA(
    isA<ValidationFailure>().having((f) => f.message, 'message', message),
  );

  Future<void> expectNothingRecorded() async {
    expect(await db.select(db.customerRentalTable).get(), isEmpty);
    expect(await db.select(db.containerMovementTable).get(), isEmpty);
    expect(await pending(), isEmpty);
    expect(await balance(), 0);
    expect(await unitsInFavor(), 0);
  }

  group('the start of 3 dispensers', () {
    test('charges the fee × 3 once, credits the bidones × 3 and delivers 3 '
        'carried by the start', () async {
      await start(delivered: 3);

      final rental = await db.select(db.customerRentalTable).getSingle();
      expect(rental.quantity, 3);
      expect(rental.fee, 129000);
      expect(rental.unitFee, 43000);
      expect(await balance(), 129000);
      expect(await unitsInFavor(), 12);
      final movement = (await dispenserMovements()).single;
      expect(movement.rentalStartId, rental.rentalId);
      expect((movement.deliveredQuantity, movement.returnedQuantity), (3, 0));
      expect(await custody(), 3);
      expect(await truck(), 2);
      expect(await pendingOf(PendingEntity.containerMovement), isEmpty);
    });

    test('the fee is the agreement in force × 3', () async {
      await db
          .into(db.customerAgreementTable)
          .insert(
            CustomerAgreementTableCompanion.insert(
              customerId: 'c-1',
              productId: 'rental',
              unitPrice: 40000,
              validFrom: '2026-11-01',
              serverId: const drift.Value(7),
            ),
          );
      await start(delivered: 3);

      final rental = await db.select(db.customerRentalTable).getSingle();
      expect(rental.fee, 120000);
      expect(rental.unitFee, 40000);
      expect(await balance(), 120000);
    });

    test('paid now it cannot exceed the fee × 3', () async {
      await expectLater(
        start(delivered: 3, feePayment: const PaymentSplit(cash: 129001)),
        failsWith(StartRentalUseCase.feePaymentOutOfRange(129000)),
      );
      await expectNothingRecorded();

      await start(delivered: 3, feePayment: const PaymentSplit(cash: 129000));
      expect(await balance(), 0);
    });

    test(
      'paid now in part (S4), the rest of the fee × 3 stays as debt',
      () async {
        await start(delivered: 3, feePayment: const PaymentSplit(cash: 43000));
        expect(await balance(), 86000);
      },
    );

    test('leaves up to the bidones × 3 now', () async {
      await expectLater(
        start(delivered: 3, bidones: 13),
        failsWith(StartRentalUseCase.bidonesOutOfRange(12)),
      );
      await expectNothingRecorded();

      final result = await start(delivered: 3, bidones: 12);
      expect(result, (bidonesLeft: 12, unitsInFavor: 0));
    });
  });

  group('the dispensers it delivers are the ones the customer lacks', () {
    test('holding 1 of 3 it delivers exactly 2, no more, no fewer', () async {
      await hold(1);
      for (final wrong in [0, 1, 3]) {
        await expectLater(
          start(delivered: wrong),
          failsWith(StartRentalUseCase.dispensersToDeliver(2, held: 1)),
          reason: 'delivering $wrong',
        );
      }
      expect(await db.select(db.customerRentalTable).get(), isEmpty);
      expect(await custody(), 1);

      await start(delivered: 2);
      expect((await dispenserMovements()).single.deliveredQuantity, 2);
      expect(await custody(), 3);
      expect(await truck(), 3);
    });

    test('holding all 3 it delivers none', () async {
      await hold(3);
      await expectLater(
        start(delivered: 1),
        failsWith(StartRentalUseCase.dispensersAlreadyHeld(3)),
      );

      await start(delivered: 0);
      expect(await dispenserMovements(), isEmpty);
      expect(await custody(), 3);
      expect((await startBody(flag: true))['dispensers_delivered'], 0);
    });

    test('one dispenser keeps the messages of S12', () async {
      await expectLater(
        start(quantity: 1, delivered: 0),
        failsWith(StartRentalUseCase.dispenserRequired),
      );
      await hold(1);
      await expectLater(
        start(quantity: 1, delivered: 1),
        failsWith(StartRentalUseCase.dispenserAlreadyHeld),
      );
    });
  });

  group('the quantity', () {
    test('goes from 1 to 20', () async {
      for (final wrong in [0, 21]) {
        await expectLater(
          start(quantity: wrong, delivered: wrong),
          failsWith(StartRentalUseCase.quantityOutOfRange),
        );
      }
      await expectNothingRecorded();
    });

    test('with RENTAL_DELIVERIES off only 1 is taken', () async {
      await expectLater(
        start(quantity: 2, delivered: 2, carry: false),
        failsWith(StartRentalUseCase.quantityNeedsServer),
      );
      await expectNothingRecorded();
    });
  });

  group('the push', () {
    test('with RENTAL_DELIVERIES on it sends quantity and '
        'dispensers_delivered, no bool', () async {
      await hold(1);
      await start(delivered: 2);

      final rental = await db.select(db.customerRentalTable).getSingle();
      expect(await startBody(flag: true), {
        'uuid': rental.rentalId,
        'customer_id': 10,
        'product_id': 3,
        'started_at': now.toUtc().toIso8601String(),
        'visit_id': 77,
        'quantity': 3,
        'dispensers_delivered': 2,
      });
    });

    test('with RENTAL_DELIVERIES on a start of 1 sends quantity 1', () async {
      await start(quantity: 1, delivered: 1);

      final body = await startBody(flag: true);
      expect(body['quantity'], 1);
      expect(body['dispensers_delivered'], 1);
      expect(body.containsKey('dispenser_delivered'), isFalse);
    });

    test('with RENTAL_DELIVERIES off the body stays as before', () async {
      await start(quantity: 1, delivered: 1, carry: false);

      final rental = await db.select(db.customerRentalTable).getSingle();
      expect(await startBody(flag: false), {
        'uuid': rental.rentalId,
        'customer_id': 10,
        'product_id': 3,
        'started_at': now.toUtc().toIso8601String(),
        'visit_uuid': 'v-1',
      });
    });

    test('rejected, the fee × 3, the bidones × 3 and the 2 delivered '
        'dispensers go back', () async {
      await hold(1);
      await start(delivered: 2);
      await answerStart('rejected');

      expect(await db.select(db.customerRentalTable).get(), isEmpty);
      expect(await balance(), 0);
      expect(await unitsInFavor(), 0);
      expect(await dispenserMovements(), isEmpty);
      expect(await custody(), 1);
      expect(await truck(), 5);
    });

    test(
      'accepted, the server balance and custody count them once, and '
      "the bootstrap links the server's movement to the carried one",
      () async {
        await start(delivered: 3);
        await answerStart('accepted');
        expect(await balance(), 129000);
        expect(await custody(), 3);

        final rental = await db.select(db.customerRentalTable).getSingle();
        await BalanceApplier(db).applyChanges({
          'customer_balances': [
            {'id': 400, 'customer_id': 10, 'current_balance': '129000.00'},
          ],
        }, await pullContext(db));
        await Custody(db).reconcile('c-1', dispenser, 3);
        await ContainerMovementApplier(db).storeToday([
          {
            'id': 5001,
            'client_uuid': rental.rentalId,
            'customer_id': 10,
            'container_type_id': 5,
            'movement_type': 'DELIVERED',
            'quantity': 3,
            'visit_id': 77,
            'sale_id': null,
            'reverses_movement_id': null,
            'created_at': now.toUtc().toIso8601String(),
          },
        ], await pullContext(db));

        expect(await balance(), 129000);
        expect(await custody(), 3);
        final movement = (await dispenserMovements()).single;
        expect(movement.serverId, 5001);
        expect(movement.deliveredQuantity, 3);
        expect(await truck(), 2);
      },
    );
  });
}
