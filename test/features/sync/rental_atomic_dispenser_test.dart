import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/data/repositories/custody.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/usecases/register_debt_payment.usecase.dart';
import 'package:app/features/products/data/repositories/drift.product.repository.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/domain/models/rental_end_reason.dart';
import 'package:app/features/rentals/domain/usecases/end_rental.usecase.dart';
import 'package:app/features/rentals/domain/usecases/start_rental.usecase.dart';
import 'package:app/features/sales/data/repositories/drift.sale.repository.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/pull/container_movement_applier.dart';
import 'package:app/features/sync/push/container_movement_pusher.dart';
import 'package:app/features/sync/push/customer_rental_ending_pusher.dart';
import 'package:app/features/sync/push/customer_rental_start_pusher.dart';
import 'package:app/features/sync/push/entity_pusher.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';

import '../../support/fake_http_adapter.dart';
import 'pull/pull_support.dart';

/// The rental start and ending carry the dispenser (S13 CONTRATO): with
/// RENTAL_DELIVERIES on, `dispensers_delivered` / `dispensers_returned` and
/// the visit travel with them and the dispenser movement is never pushed
/// on its own; off, every body stays as before.
void main() {
  late AppDatabase db;
  final now = DateTime(2026, 11, 25, 10, 30);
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
    await db
        .into(db.containerTypeTable)
        .insert(
          ContainerTypeTableCompanion.insert(
            id: const drift.Value(5),
            code: dispenser,
          ),
        );
    await db
        .into(db.productTable)
        .insert(
          ProductTableCompanion.insert(
            productId: const drift.Value('rental'),
            name: 'Alquiler',
            price: 43000,
            isRental: const drift.Value(true),
            containerTypeId: const drift.Value(5),
            serverId: const drift.Value(3),
          ),
        );
    await db
        .into(db.routeTable)
        .insert(
          RouteTableCompanion.insert(
            routeId: const drift.Value('r-1'),
            route_date: '2026-11-25',
            serverId: const drift.Value(40),
          ),
        );
    for (final stop in ['stop-1', 'stop-2']) {
      await db
          .into(db.routeStopTable)
          .insert(
            RouteStopTableCompanion.insert(
              routeStopId: drift.Value(stop),
              routeId: 'r-1',
              customerId: 'c-1',
              sequence: 1,
              scheduledAt: DateTime(2026, 11, 25),
            ),
          );
    }
    await db
        .into(db.routeContainerLoadTable)
        .insert(
          RouteContainerLoadTableCompanion.insert(
            id: const drift.Value(1),
            routeId: 'r-1',
            containerType: dispenser,
            quantity: 3,
            type: 'load',
            loadedAt: DateTime(2026, 11, 25, 8),
          ),
        );
  });
  tearDown(() => db.close());

  /// The visit of stop-1, recorded; with a server id once sent.
  Future<void> recordVisit({int? serverId}) => db
      .into(db.visitTable)
      .insert(
        VisitTableCompanion.insert(
          visitId: const drift.Value('v-1'),
          routeStopId: 'stop-1',
          customerId: 'c-1',
          visitType: 'delivery',
          arrived_at: now,
          serverId: drift.Value(serverId),
        ),
      );

  Future<List<PendingChange>> pending() =>
      DriftPendingChangeRepository(db).getPending();

  Future<List<PendingChange>> pendingOf(PendingEntity entity) async => [
    for (final c in await pending())
      if (c.entity == entity) c,
  ];

  Future<int> custody() => Custody(db).quantityOf('c-1', dispenser);

  Future<int?> truck() async => (await DriftInventoryRepository(
    db,
  ).watchTruckContainers(now, dispenser).first)?.remaining;

  Future<List<ContainerMovementTableData>> dispenserMovements() async => [
    for (final m in await db.select(db.containerMovementTable).get())
      if (m.containerType == dispenser) m,
  ];

  Future<void> start({required bool carry, String? visitId, Customer? who}) =>
      StartRentalUseCase(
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
        carryDispenser: carry,
        transaction: driftTransactionRunner(db),
        now: () => now,
      ).execute(
        customer: who ?? customer,
        productId: 'rental',
        dispensersDelivered: 1,
        bidones: 0,
        visitId: visitId,
      );

  Future<void> seedActiveRental() async {
    await db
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
    await Custody(db).post('c-1', dispenser, 1);
  }

  Future<void> end({
    required bool carry,
    bool returned = true,
    String? visitId,
  }) =>
      EndRentalUseCase(
        DriftRentalRepository(db),
        inventory: DriftInventoryRepository(db),
        carryDispenser: carry,
        transaction: driftTransactionRunner(db),
        now: () => now,
      ).execute(
        rentalId: 'rent-1',
        reason: RentalEndReason.moved,
        dispensersReturned: returned ? 1 : 0,
        visitId: visitId,
      );

  /// A dispenser movement as the bootstrap sends it, in the visit of
  /// stop-1 (server id 77).
  Json serverMovement(
    int id,
    String? clientUuid, {
    String type = 'DELIVERED',
    int customerId = 10,
  }) => {
    'id': id,
    'client_uuid': clientUuid,
    'customer_id': customerId,
    'container_type_id': 5,
    'movement_type': type,
    'quantity': 1,
    'visit_id': 77,
    'sale_id': null,
    'reverses_movement_id': null,
    'created_at': now.toUtc().toIso8601String(),
  };

  Future<Json> startBody({required bool flag}) async {
    final plan = await CustomerRentalStartPusher(
      db,
      today: () => now,
      rentalDeliveries: flag,
    ).plan(await pendingOf(PendingEntity.customerRentalStart));
    return plan.records.single.body;
  }

  Future<PushPlan> endingPlan({required bool flag}) async =>
      CustomerRentalEndingPusher(
        db,
        today: () => now,
        rentalDeliveries: flag,
      ).plan(await pendingOf(PendingEntity.customerRentalEnding));

  /// One push of [pusher] answered with [status] for every record.
  Future<void> answer(EntityPusher pusher, String status) async {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = FakeHttpAdapter((options) {
        final body = Map<String, dynamic>.from(options.data as Map);
        final records = body[pusher.wireKey] as List;
        return FakeHttpAdapter.json(200, {
          'data': {
            pusher.wireKey: [
              for (final r in records)
                {
                  'uuid': (r as Map)['uuid'],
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

  group('with RENTAL_DELIVERIES off every body stays as before', () {
    test('the start sends visit_uuid and no dispenser field; the dispenser '
        'goes as its own movement', () async {
      await recordVisit(serverId: 77);
      await start(carry: false, visitId: 'stop-1');

      final body = await startBody(flag: false);
      expect(body, {
        'uuid': body['uuid'],
        'customer_id': 10,
        'product_id': 3,
        'started_at': now.toUtc().toIso8601String(),
        'visit_uuid': 'v-1',
      });
      final movement = (await dispenserMovements()).single;
      expect(movement.rentalStartId, isNull);
      final plan = await ContainerMovementPusher(
        db,
        today: () => now,
        rentalDeliveries: false,
      ).plan(await pendingOf(PendingEntity.containerMovement));
      expect(plan.records.single.body['movement_type'], 'DELIVERED');
      expect(plan.records.single.body['visit_id'], 77);
    });

    test('the ending sends no visit nor dispenser field, made in a visit or '
        'not; the return goes as its own movement', () async {
      await recordVisit(serverId: 77);
      await seedActiveRental();
      await end(carry: false, visitId: 'stop-1');

      final record = (await endingPlan(flag: false)).records.single;
      expect(record.body, {
        'uuid': record.uuid,
        'customer_id': 10,
        'product_id': 3,
        'ended_at': now.toUtc().toIso8601String(),
        'reason': 'Se mudó',
      });
      expect(await pendingOf(PendingEntity.containerMovement), hasLength(1));
      expect((await dispenserMovements()).single.rentalEndingId, isNull);
    });

    test('an ending tied to an open visit does not wait', () async {
      await seedActiveRental();
      await end(carry: false, visitId: 'stop-2');

      expect((await endingPlan(flag: false)).records, hasLength(1));
    });

    test('a rejected start keeps the dispenser movement', () async {
      await start(carry: false);
      await answer(
        CustomerRentalStartPusher(
          db,
          today: () => now,
          rentalDeliveries: false,
        ),
        'rejected',
      );

      expect(await db.select(db.customerRentalTable).get(), isEmpty);
      expect(await dispenserMovements(), hasLength(1));
      expect(await custody(), 1);
    });

    test('a rejected ending keeps the dispenser return', () async {
      await seedActiveRental();
      await end(carry: false);
      await answer(
        CustomerRentalEndingPusher(
          db,
          today: () => now,
          rentalDeliveries: false,
        ),
        'rejected',
      );

      expect(
        (await db.select(db.customerRentalTable).getSingle()).enabled,
        isTrue,
      );
      expect(await dispenserMovements(), hasLength(1));
      expect(await custody(), 0);
    });

    test('the push order is unchanged', () {
      expect(
        [
          for (final p in SyncEngine.defaultPushers(
            db,
            rentalSubscription: true,
          ))
            p.wireKey,
        ],
        [
          'customers',
          'customer_addresses',
          'customer_preferences',
          'customer_agreements',
          'route_stops',
          'scheduled_visits',
          'route_stop_orders',
          'visits',
          'customer_rental_starts',
          'sales',
          'container_movements',
          'payments',
          'sale_cancellations',
          'payment_cancellations',
          'balance_corrections',
          'customer_rental_endings',
          'customer_rental_schedules',
        ],
      );
    });
  });

  group('with RENTAL_DELIVERIES on the start carries the dispenser', () {
    test("a server movement with another device's uuid is not taken for the "
        "start's own", () async {
      await recordVisit(serverId: 77);
      await start(carry: true, visitId: 'stop-1');
      await answer(
        CustomerRentalStartPusher(db, today: () => now, rentalDeliveries: true),
        'accepted',
      );
      final rentalId =
          (await db.select(db.customerRentalTable).getSingle()).rentalId;
      const foreign = '11111111-2222-4333-8444-555555555555';
      await ContainerMovementApplier(db).storeToday([
        serverMovement(4000, foreign),
        serverMovement(5001, rentalId),
      ], await pullContext(db));

      final rows = await dispenserMovements();
      expect(rows.firstWhere((m) => m.rentalStartId != null).serverId, 5001);
      expect(
        rows.firstWhere((m) => m.containerMovementId == foreign).serverId,
        4000,
      );
      expect(rows, hasLength(2));
    });

    test('a server movement without a uuid is not taken for the start\'s '
        'own', () async {
      await recordVisit(serverId: 77);
      await start(carry: true, visitId: 'stop-1');
      await answer(
        CustomerRentalStartPusher(db, today: () => now, rentalDeliveries: true),
        'accepted',
      );

      await ContainerMovementApplier(
        db,
      ).storeToday([serverMovement(5001, null)], await pullContext(db));

      final rows = await dispenserMovements();
      expect(rows, hasLength(2));
      expect(rows.firstWhere((m) => m.rentalStartId != null).serverId, isNull);
      expect(rows.firstWhere((m) => m.rentalStartId == null).serverId, 5001);
    });

    test('two starts in the same visit each take their own server '
        'movement', () async {
      await db
          .into(db.customerTable)
          .insert(
            CustomerTableCompanion.insert(
              customerId: const drift.Value('c-2'),
              name: 'Almacén',
              serverId: const drift.Value(11),
            ),
          );
      await recordVisit(serverId: 77);
      await start(carry: true, visitId: 'stop-1');
      await start(
        carry: true,
        visitId: 'stop-1',
        who: Customer(
          id: 'c-2',
          name: 'Almacén',
          addresses: const [],
          preferences: const [],
        ),
      );
      await answer(
        CustomerRentalStartPusher(db, today: () => now, rentalDeliveries: true),
        'accepted',
      );
      final rentalOf = {
        for (final r in await db.select(db.customerRentalTable).get())
          r.customerId: r.rentalId,
      };

      await ContainerMovementApplier(db).storeToday([
        serverMovement(902, rentalOf['c-2'], customerId: 11),
        serverMovement(901, rentalOf['c-1']),
      ], await pullContext(db));

      final rows = await dispenserMovements();
      expect(rows, hasLength(2));
      expect(
        {for (final m in rows) m.rentalStartId: m.serverId},
        {rentalOf['c-1']: 901, rentalOf['c-2']: 902},
      );
    });

    test('its own movement never takes the start uuid as id', () async {
      await start(carry: true);

      final rental = await db.select(db.customerRentalTable).getSingle();
      final movement = (await dispenserMovements()).single;
      expect(movement.rentalStartId, rental.rentalId);
      expect(movement.containerMovementId, isNot(rental.rentalId));
    });

    test(
      'quantity, dispensers_delivered and the visit by server id; the movement '
      'counts in custody and on the truck but is never queued',
      () async {
        await recordVisit(serverId: 77);
        await start(carry: true, visitId: 'stop-1');

        final body = await startBody(flag: true);
        final rental = await db.select(db.customerRentalTable).getSingle();
        expect(body, {
          'uuid': rental.rentalId,
          'customer_id': 10,
          'product_id': 3,
          'started_at': now.toUtc().toIso8601String(),
          'visit_id': 77,
          'quantity': 1,
          'dispensers_delivered': 1,
        });
        final movement = (await dispenserMovements()).single;
        expect(movement.rentalStartId, rental.rentalId);
        expect(movement.visitId, 'stop-1');
        expect((movement.deliveredQuantity, movement.returnedQuantity), (1, 0));
        expect(await pendingOf(PendingEntity.containerMovement), isEmpty);
        expect(await custody(), 1);
        expect(await truck(), 2);
      },
    );

    test('a visit not sent yet goes by uuid', () async {
      await recordVisit();
      await start(carry: true, visitId: 'stop-1');

      final body = await startBody(flag: true);
      expect(body['visit_uuid'], 'v-1');
      expect(body.containsKey('visit_id'), isFalse);
    });

    test('without a visit there is no visit field', () async {
      await start(carry: true);

      final body = await startBody(flag: true);
      expect(body.containsKey('visit_id'), isFalse);
      expect(body.containsKey('visit_uuid'), isFalse);
      expect(body['dispensers_delivered'], 1);
      expect(body.containsKey('dispenser_delivered'), isFalse);
    });

    test('holding a dispenser, dispensers_delivered is 0', () async {
      await Custody(db).post('c-1', dispenser, 1);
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
        carryDispenser: true,
        transaction: driftTransactionRunner(db),
        now: () => now,
      ).execute(
        customer: customer,
        productId: 'rental',
        dispensersDelivered: 0,
        bidones: 0,
      );

      expect((await startBody(flag: true))['dispensers_delivered'], 0);
      expect(await dispenserMovements(), isEmpty);
    });

    test('it counts once in custody before and after the server accepts '
        'it', () async {
      await start(carry: true);
      // The server does not hold it yet: the pending start adds it.
      await Custody(db).reconcile('c-1', dispenser, 0);
      expect(await custody(), 1);

      await answer(
        CustomerRentalStartPusher(db, today: () => now, rentalDeliveries: true),
        'accepted',
      );
      // Now the server's custody holds it.
      await Custody(db).reconcile('c-1', dispenser, 1);
      expect(await custody(), 1);
    });

    test('a rejected start takes the dispenser back: the server kept '
        'nothing', () async {
      await start(carry: true, visitId: 'stop-1');
      await recordVisit();
      await answer(
        CustomerRentalStartPusher(db, today: () => now, rentalDeliveries: true),
        'rejected',
      );

      expect(await db.select(db.customerRentalTable).get(), isEmpty);
      expect(await dispenserMovements(), isEmpty);
      expect(await custody(), 0);
      expect(await truck(), 3);
      expect(await pendingOf(PendingEntity.containerMovement), isEmpty);
    });

    test("the bootstrap links the server's movement of the start, under "
        "the start's uuid, to the local one instead of storing it "
        'twice', () async {
      await recordVisit(serverId: 77);
      await start(carry: true, visitId: 'stop-1');
      await answer(
        CustomerRentalStartPusher(db, today: () => now, rentalDeliveries: true),
        'accepted',
      );
      final rentalId =
          (await db.select(db.customerRentalTable).getSingle()).rentalId;

      await ContainerMovementApplier(
        db,
      ).storeToday([serverMovement(900, rentalId)], await pullContext(db));

      final movement = (await dispenserMovements()).single;
      expect(movement.serverId, 900);
      expect(movement.rentalStartId, rentalId);
      await Custody(db).reconcile('c-1', dispenser, 1);
      expect(await custody(), 1);
      expect(await truck(), 2);
    });
  });

  group('with RENTAL_DELIVERIES on the ending carries the dispenser', () {
    setUp(seedActiveRental);

    test('dispensers_returned and the visit; the return counts but is never '
        'queued', () async {
      await recordVisit(serverId: 77);
      await end(carry: true, visitId: 'stop-1');

      final record = (await endingPlan(flag: true)).records.single;
      expect(record.body, {
        'uuid': record.uuid,
        'customer_id': 10,
        'product_id': 3,
        'ended_at': now.toUtc().toIso8601String(),
        'reason': 'Se mudó',
        'visit_id': 77,
        'dispensers_returned': 1,
      });
      final movement = (await dispenserMovements()).single;
      expect(movement.rentalEndingId, 'rent-1');
      expect(movement.visitId, 'stop-1');
      expect(await pendingOf(PendingEntity.containerMovement), isEmpty);
      expect(await custody(), 0);
      expect(await truck(), 4);
    });

    test('"No" sends dispensers_returned 0 and moves nothing', () async {
      await end(carry: true, returned: false);

      final body = (await endingPlan(flag: true)).records.single.body;
      expect(body['dispensers_returned'], 0);
      expect(body.containsKey('dispenser_returned'), isFalse);
      expect(body.containsKey('visit_id'), isFalse);
      expect(body.containsKey('visit_uuid'), isFalse);
      expect(await dispenserMovements(), isEmpty);
    });

    test('tied to a visit still open, it waits for the visit', () async {
      await end(carry: true, visitId: 'stop-2');

      final plan = await endingPlan(flag: true);
      expect(plan.records, isEmpty);
      expect(plan.rejections, isEmpty);
    });

    test('it counts once in custody before and after the server accepts '
        'it', () async {
      await end(carry: true);
      await Custody(db).reconcile('c-1', dispenser, 1);
      expect(await custody(), 0);

      await answer(
        CustomerRentalEndingPusher(
          db,
          today: () => now,
          rentalDeliveries: true,
        ),
        'accepted',
      );
      await Custody(db).reconcile('c-1', dispenser, 0);
      expect(await custody(), 0);
    });

    test("the bootstrap links the server's return of the ending, under "
        "the ending's uuid, to the local one instead of storing it "
        'twice', () async {
      await recordVisit(serverId: 77);
      await end(carry: true, visitId: 'stop-1');
      final endingUuid = (await endingPlan(flag: true)).records.single.uuid;
      await answer(
        CustomerRentalEndingPusher(
          db,
          today: () => now,
          rentalDeliveries: true,
        ),
        'accepted',
      );

      await ContainerMovementApplier(db).storeToday([
        serverMovement(910, endingUuid, type: 'RETURNED'),
      ], await pullContext(db));

      final movement = (await dispenserMovements()).single;
      expect(movement.serverId, 910);
      expect(movement.rentalEndingId, 'rent-1');
      expect(movement.containerMovementId, isNot(endingUuid));
      await Custody(db).reconcile('c-1', dispenser, 0);
      expect(await custody(), 0);
      expect(await truck(), 4);
    });

    test('a server return without a uuid is not taken for the ending\'s '
        'own', () async {
      await recordVisit(serverId: 77);
      await end(carry: true, visitId: 'stop-1');
      await answer(
        CustomerRentalEndingPusher(
          db,
          today: () => now,
          rentalDeliveries: true,
        ),
        'accepted',
      );

      await ContainerMovementApplier(db).storeToday([
        serverMovement(910, null, type: 'RETURNED'),
      ], await pullContext(db));

      final rows = await dispenserMovements();
      expect(rows, hasLength(2));
      expect(rows.firstWhere((m) => m.rentalEndingId != null).serverId, isNull);
    });

    test('a rejected ending takes the return back with it', () async {
      await end(carry: true);
      await answer(
        CustomerRentalEndingPusher(
          db,
          today: () => now,
          rentalDeliveries: true,
        ),
        'rejected',
      );

      expect(
        (await db.select(db.customerRentalTable).getSingle()).enabled,
        isTrue,
      );
      expect(await dispenserMovements(), isEmpty);
      expect(await custody(), 1);
    });
  });

  group('the movement pusher with RENTAL_DELIVERIES on', () {
    test('settles a carried movement that was queued without sending '
        'it', () async {
      await start(carry: true);
      final movement = (await dispenserMovements()).single;
      await DriftPendingChangeRepository(db).enqueue(
        entity: PendingEntity.containerMovement,
        entityId: movement.containerMovementId,
        action: PendingAction.insert,
      );
      final change = (await pendingOf(PendingEntity.containerMovement)).single;

      final plan = await ContainerMovementPusher(
        db,
        today: () => now,
        rentalDeliveries: true,
      ).plan([change]);

      expect(plan.records, isEmpty);
      expect(plan.settled, [change.id]);
    });

    test('rental starts go after the visits and before the sales, the '
        'rental deliveries and the container movements', () {
      final names = [
        for (final p in SyncEngine.defaultPushers(
          db,
          rentalSubscription: true,
          rentalDeliveries: true,
        ))
          p.wireKey,
      ];
      final starts = names.indexOf('customer_rental_starts');
      expect(starts, greaterThan(names.indexOf('visits')));
      expect(starts, lessThan(names.indexOf('sales')));
      expect(starts, lessThan(names.indexOf('rental_deliveries')));
      expect(starts, lessThan(names.indexOf('container_movements')));
    });
  });
}
