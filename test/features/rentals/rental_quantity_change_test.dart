import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/history/data/repositories/history.repository.dart';
import 'package:app/features/history/domain/models/history_entry_type.dart';
import 'package:app/features/inventory/data/repositories/custody.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/payments/data/repositories/customer_account.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/domain/models/rental_end_reason.dart';
import 'package:app/features/rentals/domain/usecases/change_rental_quantity.usecase.dart';
import 'package:app/features/rentals/domain/usecases/end_rental.usecase.dart';
import 'package:app/features/rentals/domain/usecases/start_rental.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/pull/container_movement_applier.dart';
import 'package:app/features/sync/pull/customer_rental_applier.dart';
import 'package:app/features/sync/push/container_movement_pusher.dart';
import 'package:app/features/sync/push/customer_rental_ending_pusher.dart';
import 'package:app/features/sync/push/customer_rental_quantity_change_pusher.dart';
import 'package:app/features/sync/push/entity_pusher.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';

import '../../support/fake_http_adapter.dart';
import '../sync/pull/pull_support.dart';

/// The ending of a rental of N dispensers (S15: `dispensers_returned`) and
/// a change of its quantity (`customer_rental_quantity_changes`, with
/// `dispensers_moved`): the dispensers move now, carried by that record,
/// counted once in custody and on the truck while it is pending, accepted,
/// rejected and after the bootstrap.
void main() {
  late AppDatabase db;
  final now = DateTime(2026, 11, 30, 10, 30);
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
            route_date: '2026-11-30',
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
              scheduledAt: DateTime(2026, 11, 30),
            ),
          );
    }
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
    // An active rental of 3 dispensers, the 3 in custody.
    await db
        .into(db.customerRentalTable)
        .insert(
          CustomerRentalTableCompanion.insert(
            rentalId: const drift.Value('rent-1'),
            customerId: 'c-1',
            productId: 'rental',
            startedOn: const drift.Value('2026-11-05'),
            nextChargeOn: const drift.Value('2026-12-05'),
            fee: const drift.Value(129000),
            unitFee: const drift.Value(43000),
            quantity: const drift.Value(3),
            serverId: const drift.Value(80),
          ),
        );
    await Custody(db).post('c-1', dispenser, 3);
  });
  tearDown(() => db.close());

  Future<int> custody() => Custody(db).quantityOf('c-1', dispenser);
  Future<int> balance() => CustomerAccount(db).balanceOf('c-1');
  Future<int?> truck() async => (await DriftInventoryRepository(
    db,
  ).watchTruckContainers(now, dispenser).first)?.remaining;
  Future<CustomerRentalTableData> rental() =>
      db.select(db.customerRentalTable).getSingle();
  Future<List<PendingChange>> pending() =>
      DriftPendingChangeRepository(db).getPending();
  Future<List<PendingChange>> pendingOf(PendingEntity entity) async => [
    for (final c in await pending())
      if (c.entity == entity) c,
  ];
  Future<List<ContainerMovementTableData>> movements() =>
      db.select(db.containerMovementTable).get();

  Matcher failsWith(String message) => throwsA(
    isA<ValidationFailure>().having((f) => f.message, 'message', message),
  );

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
                  if (status == 'accepted')
                    'review_reasons': [
                      'Cantidad del alquiler cambiada por el repartidor.',
                    ],
                  if (status == 'rejected')
                    'error':
                        'El cliente no tiene un alquiler activo de ese '
                        'producto.',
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

  /// A dispenser movement as the bootstrap sends it.
  Json serverMovement(int id, String clientUuid, String type, int quantity) => {
    'id': id,
    'client_uuid': clientUuid,
    'customer_id': 10,
    'container_type_id': 5,
    'movement_type': type,
    'quantity': quantity,
    'visit_id': 77,
    'sale_id': null,
    'reverses_movement_id': null,
    'created_at': now.toUtc().toIso8601String(),
  };

  group('the ending of 3 dispensers', () {
    Future<void> end(int returned, {bool carry = true}) =>
        EndRentalUseCase(
          DriftRentalRepository(db),
          inventory: DriftInventoryRepository(db),
          carryDispenser: carry,
          transaction: driftTransactionRunner(db),
          now: () => now,
        ).execute(
          rentalId: 'rent-1',
          reason: RentalEndReason.moved,
          dispensersReturned: returned,
          visitId: 'stop-1',
        );

    CustomerRentalEndingPusher pusher() => CustomerRentalEndingPusher(
      db,
      today: () => now,
      rentalDeliveries: true,
    );

    test('takes back the 2 that came back, carried by the ending, and '
        'sends dispensers_returned 2', () async {
      await end(2);

      final movement = (await movements()).single;
      expect(movement.rentalEndingId, 'rent-1');
      expect((movement.deliveredQuantity, movement.returnedQuantity), (0, 2));
      expect(await custody(), 1);
      expect(await truck(), 7);
      expect(await pendingOf(PendingEntity.containerMovement), isEmpty);
      final record = (await pusher().plan(
        await pendingOf(PendingEntity.customerRentalEnding),
      )).records.single;
      expect(record.body, {
        'uuid': record.uuid,
        'customer_id': 10,
        'product_id': 3,
        'ended_at': now.toUtc().toIso8601String(),
        'reason': 'Se mudó',
        'visit_id': 77,
        'dispensers_returned': 2,
      });
    });

    test('none back sends dispensers_returned 0 and moves nothing', () async {
      await end(0);

      expect(await movements(), isEmpty);
      expect(await custody(), 3);
      final body = (await pusher().plan(
        await pendingOf(PendingEntity.customerRentalEnding),
      )).records.single.body;
      expect(body['dispensers_returned'], 0);
    });

    test('more than the rental covers, or fewer than 0, is refused and '
        'records nothing', () async {
      for (final wrong in [4, -1]) {
        await expectLater(
          end(wrong),
          failsWith(EndRentalUseCase.dispensersReturnedOutOfRange(3)),
        );
      }
      expect((await rental()).enabled, isTrue);
      expect(await movements(), isEmpty);
      expect(await pending(), isEmpty);
      expect(await custody(), 3);
    });

    test('rejected, the rental is active again and the return goes', () async {
      await end(2);
      await answer(pusher(), 'rejected');

      expect((await rental()).enabled, isTrue);
      expect(await movements(), isEmpty);
      expect(await custody(), 3);
      expect(await truck(), 5);
    });

    test(
      "the bootstrap links the server's return to the carried one",
      () async {
        await end(2);
        final uuid = (await pusher().plan(
          await pendingOf(PendingEntity.customerRentalEnding),
        )).records.single.uuid;
        await answer(pusher(), 'accepted');
        await Custody(db).reconcile('c-1', dispenser, 1);
        await ContainerMovementApplier(db).storeToday([
          serverMovement(910, uuid, 'RETURNED', 2),
        ], await pullContext(db));

        final movement = (await movements()).single;
        expect(movement.serverId, 910);
        expect(movement.returnedQuantity, 2);
        expect(await custody(), 1);
        expect(await truck(), 7);
      },
    );
  });

  group('a quantity change', () {
    ChangeRentalQuantityUseCase useCase({bool enabled = true}) =>
        ChangeRentalQuantityUseCase(
          DriftRentalRepository(db),
          inventory: DriftInventoryRepository(db),
          enabled: enabled,
          transaction: driftTransactionRunner(db),
          now: () => now,
        );

    Future<void> change(
      int quantity,
      int moved, {
      String? visitId = 'stop-1',
      bool enabled = true,
    }) => useCase(enabled: enabled).execute(
      rentalId: 'rent-1',
      quantity: quantity,
      dispensersMoved: moved,
      visitId: visitId,
    );

    CustomerRentalQuantityChangePusher pusher() =>
        CustomerRentalQuantityChangePusher(db, today: () => now);

    Future<PushPlan> plan() async => pusher().plan(
      await pendingOf(PendingEntity.customerRentalQuantityChange),
    );

    Future<CustomerRentalQuantityChangeTableData> changeRow() =>
        db.select(db.customerRentalQuantityChangeTable).getSingle();

    group('up from 3 to 5', () {
      test('updates the quantity now, charges nothing, delivers the 2 '
          'carried by the change and counts them once', () async {
        await change(5, 2);

        expect((await rental()).quantity, 5);
        // The fee shown is the new monthly one, as the server sends it; it
        // charges nothing now.
        expect((await rental()).fee, 215000);
        expect(await balance(), 0);
        final row = await changeRow();
        expect((row.previousQuantity, row.quantity), (3, 5));
        expect(row.dispensersMoved, 2);
        final movement = (await movements()).single;
        expect(movement.rentalQuantityChangeId, row.changeId);
        expect(movement.visitId, 'stop-1');
        expect((movement.deliveredQuantity, movement.returnedQuantity), (2, 0));
        expect(await custody(), 5);
        expect(await truck(), 3);
        expect(await pendingOf(PendingEntity.containerMovement), isEmpty);
        expect(
          [for (final c in await pending()) c.entity],
          [PendingEntity.customerRentalQuantityChange],
        );
        // Pending, a pull keeps both the custody and the quantity.
        await Custody(db).reconcile('c-1', dispenser, 3);
        expect(await custody(), 5);
        await CustomerRentalApplier(db).applyChanges({
          'customer_rentals': [
            {
              'id': 80,
              'customer_id': 10,
              'product_id': 3,
              'quantity': 3,
              'fee': '129000.00',
            },
          ],
        }, await pullContext(db));
        expect((await rental()).quantity, 5);
        expect((await rental()).fee, 215000);
      });

      test('sends the change with the visit and dispensers_moved', () async {
        await change(5, 2);

        final row = await changeRow();
        final record = (await plan()).records.single;
        expect(record.uuid, row.changeId);
        expect(record.body, {
          'uuid': row.changeId,
          'customer_id': 10,
          'product_id': 3,
          'quantity': 5,
          'changed_at': now.toUtc().toIso8601String(),
          'visit_id': 77,
          'dispensers_moved': 2,
        });
      });

      test('moving fewer than the difference delivers only those', () async {
        await change(5, 1);

        expect((await movements()).single.deliveredQuantity, 1);
        expect(await custody(), 4);
        expect((await plan()).records.single.body['dispensers_moved'], 1);
      });

      test('moving none records no movement and sends no visit', () async {
        await change(5, 0);

        expect(await movements(), isEmpty);
        expect(await custody(), 3);
        final body = (await plan()).records.single.body;
        expect(body['dispensers_moved'], 0);
        expect(body.containsKey('visit_id'), isFalse);
        expect(body.containsKey('visit_uuid'), isFalse);
      });

      test('accepted, the server keeps it once: the bootstrap links its '
          'movement under the change uuid', () async {
        await change(5, 2);
        final changeId = (await changeRow()).changeId;
        await answer(pusher(), 'accepted');

        expect(
          await pendingOf(PendingEntity.customerRentalQuantityChange),
          isEmpty,
        );
        expect((await changeRow()).serverId, 80);
        // The server now holds the 5.
        await Custody(db).reconcile('c-1', dispenser, 5);
        expect(await custody(), 5);
        await ContainerMovementApplier(db).storeToday([
          serverMovement(920, changeId, 'DELIVERED', 2),
        ], await pullContext(db));

        final movement = (await movements()).single;
        expect(movement.serverId, 920);
        expect(movement.rentalQuantityChangeId, changeId);
        expect(await custody(), 5);
        expect(await truck(), 3);
        // A pull after it is accepted takes the server's quantity.
        await CustomerRentalApplier(db).applyChanges({
          'customer_rentals': [
            {'id': 80, 'customer_id': 10, 'product_id': 3, 'quantity': 5},
          ],
        }, await pullContext(db));
        expect((await rental()).quantity, 5);
      });

      test('rejected, the quantity goes back and the delivery goes', () async {
        await change(5, 2);
        await answer(pusher(), 'rejected');

        expect((await rental()).quantity, 3);
        expect((await rental()).fee, 129000);
        expect(await movements(), isEmpty);
        expect(await custody(), 3);
        expect(await truck(), 5);
        expect(
          await pendingOf(PendingEntity.customerRentalQuantityChange),
          isEmpty,
        );
      });

      test('a reinstalled device stores the server movement once under the '
          'change uuid', () async {
        const changeUuid = '0b6b7e3c-5d2a-4c1e-9f3a-111111111111';
        await ContainerMovementApplier(db).storeToday([
          serverMovement(920, changeUuid, 'DELIVERED', 2),
        ], await pullContext(db));

        final movement = (await movements()).single;
        expect(movement.containerMovementId, changeUuid);
        expect(movement.deliveredQuantity, 2);
      });
    });

    group('down from 3 to 1', () {
      test('takes back the 2, carried by the change, with the visit', () async {
        await change(1, 2);

        expect((await rental()).quantity, 1);
        final movement = (await movements()).single;
        expect((movement.deliveredQuantity, movement.returnedQuantity), (0, 2));
        expect(await custody(), 1);
        expect(await truck(), 7);
        final body = (await plan()).records.single.body;
        expect(body['quantity'], 1);
        expect(body['dispensers_moved'], 2);
        expect(body['visit_id'], 77);
      });

      test('cannot take back more than the customer holds', () async {
        await Custody(db).post('c-1', dispenser, -2);
        await expectLater(
          change(1, 2),
          failsWith(ChangeRentalQuantityUseCase.movedOutOfRange(1)),
        );
        expect((await rental()).quantity, 3);
        expect(await movements(), isEmpty);
        expect(await pending(), isEmpty);
        expect(
          await db.select(db.customerRentalQuantityChangeTable).get(),
          isEmpty,
        );

        await change(1, 1);
        expect(await custody(), 0);
      });

      test("a server return under the change uuid links to the change's "
          'own', () async {
        await change(1, 2);
        final changeId = (await changeRow()).changeId;
        await answer(pusher(), 'accepted');
        await ContainerMovementApplier(db).storeToday([
          serverMovement(930, changeId, 'RETURNED', 2),
        ], await pullContext(db));

        final movement = (await movements()).single;
        expect(movement.serverId, 930);
        expect(movement.returnedQuantity, 2);
      });

      test('rejected, the quantity and the custody go back', () async {
        await change(1, 2);
        await answer(pusher(), 'rejected');

        expect((await rental()).quantity, 3);
        expect(await custody(), 3);
        expect(await truck(), 5);
      });
    });

    test(
      'is refused, recording nothing, for the same quantity, outside '
      '1..20, moving more than the difference, or with the flag off',
      () async {
        for (final (quantity, moved, message) in [
          (3, 0, ChangeRentalQuantityUseCase.sameQuantity),
          (0, 0, StartRentalUseCase.quantityOutOfRange),
          (21, 0, StartRentalUseCase.quantityOutOfRange),
          (5, 3, ChangeRentalQuantityUseCase.movedOutOfRange(2)),
          (5, -1, ChangeRentalQuantityUseCase.movedOutOfRange(2)),
        ]) {
          await expectLater(change(quantity, moved), failsWith(message));
        }
        await expectLater(
          change(5, 2, enabled: false),
          failsWith(StartRentalUseCase.quantityNeedsServer),
        );
        expect((await rental()).quantity, 3);
        expect(await movements(), isEmpty);
        expect(await pending(), isEmpty);
        expect(await custody(), 3);
      },
    );

    test('of a start not sent yet keeps its first fee: the pending start '
        'charges it', () async {
      await (db.update(
        db.customerRentalTable,
      )).write(const CustomerRentalTableCompanion(serverId: drift.Value(null)));
      await change(5, 2);

      expect((await rental()).quantity, 5);
      expect((await rental()).fee, 129000);
    });

    test('the sync history names it, for its customer', () async {
      await change(5, 2);

      final entry = (await DriftHistoryRepository(db).watchHistory().first)
          .singleWhere(
            (e) => e.description == 'Cantidad del alquiler cambiada',
          );
      expect(entry.type, HistoryEntryType.customer);
      expect(entry.customerId, 'c-1');
      expect(entry.customerName, 'Kiosco');
      expect(entry.amount, isNull);
    });

    test('of an ended rental is refused', () async {
      await (db.update(
        db.customerRentalTable,
      )).write(const CustomerRentalTableCompanion(enabled: drift.Value(false)));
      await expectLater(change(5, 2), throwsA(isA<NotFoundFailure>()));
    });

    test('tied to a visit still open, it waits for the visit', () async {
      await change(5, 2, visitId: 'stop-2');

      final result = await plan();
      expect(result.records, isEmpty);
      expect(result.rejections, isEmpty);
      // Its movement counts on the truck with the stop.
      expect(await truck(), 3);
    });

    test('from the profile, with no visit, it goes without one', () async {
      await change(5, 2, visitId: null);

      final body = (await plan()).records.single.body;
      expect(body.containsKey('visit_id'), isFalse);
      expect(body.containsKey('visit_uuid'), isFalse);
      expect(body['dispensers_moved'], 2);
    });

    test('a container movement queued for it anyway is settled, never '
        'sent', () async {
      await change(5, 2);
      final movement = (await movements()).single;
      await DriftPendingChangeRepository(db).enqueue(
        entity: PendingEntity.containerMovement,
        entityId: movement.containerMovementId,
        action: PendingAction.insert,
      );

      final result = await ContainerMovementPusher(
        db,
        today: () => now,
        rentalDeliveries: true,
      ).plan(await pendingOf(PendingEntity.containerMovement));
      expect(result.records, isEmpty);
      expect(result.settled, hasLength(1));
    });
  });

  group('the push order', () {
    test('quantity changes go after the starts and before the sales, only '
        'with RENTAL_DELIVERIES on', () {
      final on = [
        for (final p in SyncEngine.defaultPushers(
          db,
          rentalSubscription: true,
          rentalDeliveries: true,
        ))
          p.wireKey,
      ];
      final changes = on.indexOf('customer_rental_quantity_changes');
      expect(changes, greaterThan(on.indexOf('customer_rental_starts')));
      expect(changes, lessThan(on.indexOf('sales')));

      for (final rentalSubscription in [false, true]) {
        expect([
          for (final p in SyncEngine.defaultPushers(
            db,
            rentalSubscription: rentalSubscription,
            rentalDeliveries: false,
          ))
            p.wireKey,
        ], isNot(contains('customer_rental_quantity_changes')));
      }
    });
  });
}
