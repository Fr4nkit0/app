import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/inventory/data/repositories/custody.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/domain/models/rental_end_reason.dart';
import 'package:app/features/rentals/domain/usecases/change_rental_quantity.usecase.dart';
import 'package:app/features/rentals/domain/usecases/end_rental.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';

import '../../support/fake_http_adapter.dart';

/// Within one rental the records reach the server in the order they were
/// made: a start, quantity change or ending waits while an earlier record
/// of the same rental is still unsent (held by its open visit), so the
/// server never applies them out of order. Rejected or dismissed earlier
/// records do not hold, nor do records of another rental.
void main() {
  late AppDatabase db;
  late List<Map<String, dynamic>> requests;
  late Set<String> rejecting;
  final now = DateTime(2026, 11, 30, 10, 30);
  const dispenser = 'FRIO_Y_CALOR';
  const changes = 'customer_rental_quantity_changes';
  const endings = 'customer_rental_endings';

  Future<void> seedRental(String rentalId, String productId, int serverId) => db
      .into(db.customerRentalTable)
      .insert(
        CustomerRentalTableCompanion.insert(
          rentalId: drift.Value(rentalId),
          customerId: 'c-1',
          productId: productId,
          startedOn: const drift.Value('2026-11-05'),
          nextChargeOn: const drift.Value('2026-12-05'),
          fee: const drift.Value(129000),
          unitFee: const drift.Value(43000),
          quantity: const drift.Value(3),
          serverId: drift.Value(serverId),
        ),
      );

  setUp(() async {
    requests = [];
    rejecting = {};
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
    for (final (id, serverId) in [('rental', 3), ('rental-2', 4)]) {
      await db
          .into(db.productTable)
          .insert(
            ProductTableCompanion.insert(
              productId: drift.Value(id),
              name: 'Alquiler $id',
              price: 43000,
              isRental: const drift.Value(true),
              containerTypeId: const drift.Value(5),
              serverId: drift.Value(serverId),
            ),
          );
    }
    await db
        .into(db.routeTable)
        .insert(
          RouteTableCompanion.insert(
            routeId: const drift.Value('r-1'),
            route_date: '2026-11-30',
            serverId: const drift.Value(40),
          ),
        );
    // stop-2 is pending today with no visit recorded: its visit is open.
    await db
        .into(db.routeStopTable)
        .insert(
          RouteStopTableCompanion.insert(
            routeStopId: const drift.Value('stop-2'),
            routeId: 'r-1',
            customerId: 'c-1',
            sequence: 1,
            scheduledAt: DateTime(2026, 11, 30),
          ),
        );
    await db
        .into(db.routeContainerLoadTable)
        .insert(
          RouteContainerLoadTableCompanion.insert(
            id: const drift.Value(1),
            routeId: 'r-1',
            containerType: dispenser,
            quantity: 10,
            type: 'load',
            loadedAt: DateTime(2026, 11, 30, 8),
          ),
        );
    await seedRental('rent-1', 'rental', 80);
    await Custody(db).post('c-1', dispenser, 3);
  });
  tearDown(() => db.close());

  /// The visit of stop-2 ends: it is recorded, and sent.
  Future<void> closeVisit() => db
      .into(db.visitTable)
      .insert(
        VisitTableCompanion.insert(
          visitId: const drift.Value('v-2'),
          routeStopId: 'stop-2',
          customerId: 'c-1',
          visitType: 'delivery',
          arrived_at: now,
          serverId: const drift.Value(78),
        ),
      );

  /// Changes the quantity of [rentalId]; in the open visit when [moved].
  Future<String> change(
    int quantity, {
    String rentalId = 'rent-1',
    int moved = 0,
    String? visitId,
  }) async {
    await ChangeRentalQuantityUseCase(
      DriftRentalRepository(db),
      inventory: DriftInventoryRepository(db),
      enabled: true,
      transaction: driftTransactionRunner(db),
      now: () => now,
    ).execute(
      rentalId: rentalId,
      quantity: quantity,
      dispensersMoved: moved,
      visitId: visitId,
    );
    final rows =
        await (db.select(db.customerRentalQuantityChangeTable)
              ..where((t) => t.quantity.equals(quantity))
              ..where((t) => t.rentalId.equals(rentalId)))
            .get();
    return rows.last.changeId;
  }

  /// Ends rent-1 from the profile, with no visit.
  Future<void> end() =>
      EndRentalUseCase(
        DriftRentalRepository(db),
        inventory: DriftInventoryRepository(db),
        carryDispenser: true,
        transaction: driftTransactionRunner(db),
        now: () => now,
      ).execute(
        rentalId: 'rent-1',
        reason: RentalEndReason.moved,
        dispensersReturned: 0,
      );

  /// One sync push with every default pusher; the server accepts every
  /// record but the uuids in [rejecting].
  Future<void> push() async {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = FakeHttpAdapter((options) {
        final body = Map<String, dynamic>.from(options.data as Map);
        requests.add(body);
        return FakeHttpAdapter.json(200, {
          'data': {
            for (final MapEntry(key: key, value: records) in body.entries)
              key: [
                for (final r in records as List)
                  if (rejecting.contains((r as Map)['uuid']))
                    {
                      'uuid': r['uuid'],
                      'status': 'rejected',
                      'error': 'El alquiler ya tiene esa cantidad.',
                    }
                  else
                    {'uuid': r['uuid'], 'status': 'accepted', 'server_id': 80},
              ],
          },
        });
      });
    await SyncEngine(
      dio: dio,
      db: db,
      sync: SyncService(dio, db),
      pushers: SyncEngine.defaultPushers(
        db,
        today: () => now,
        rentalSubscription: true,
        rentalDeliveries: true,
      ),
    ).push();
  }

  /// The uuids of [key] in the last request; none when nothing went.
  List<Object?> sent(String key) => [
    if (requests.isNotEmpty)
      for (final r in requests.last[key] as List? ?? const [])
        (r as Map)['uuid'],
  ];

  Future<List<PendingEntity>> pendingEntities() async => [
    for (final c in await DriftPendingChangeRepository(db).getPending())
      c.entity,
  ];

  test('a change made after one held by its open visit waits for it, and '
      'then both go in the order they were made', () async {
    final held = await change(4, moved: 1, visitId: 'stop-2');
    final later = await change(5);

    await push();
    expect(sent(changes), isEmpty);
    expect(await pendingEntities(), [
      PendingEntity.customerRentalQuantityChange,
      PendingEntity.customerRentalQuantityChange,
    ]);

    await closeVisit();
    await push();
    expect(sent(changes), [held, later]);
    expect(await pendingEntities(), isEmpty);
  });

  test('an ending made after a change held by its open visit waits for it, '
      'and then goes after it', () async {
    final held = await change(4, moved: 1, visitId: 'stop-2');
    await end();

    await push();
    expect(sent(changes), isEmpty);
    expect(sent(endings), isEmpty);
    expect(await pendingEntities(), [
      PendingEntity.customerRentalQuantityChange,
      PendingEntity.customerRentalEnding,
    ]);

    await closeVisit();
    await push();
    expect(sent(changes), [held]);
    expect(sent(endings), hasLength(1));
    expect(await pendingEntities(), isEmpty);
  });

  test('a change of another rental is not held', () async {
    await seedRental('rent-2', 'rental-2', 81);
    await change(4, moved: 1, visitId: 'stop-2');
    final other = await change(5, rentalId: 'rent-2');

    await push();
    expect(sent(changes), [other]);
    expect(await pendingEntities(), [
      PendingEntity.customerRentalQuantityChange,
    ]);
  });

  test('a rejected earlier change does not hold a later one, nor once '
      'dismissed', () async {
    final refused = await change(4);
    rejecting.add(refused);
    await push();
    expect(sent(changes), [refused]);
    final rejected = (await DriftPendingChangeRepository(
      db,
    ).getRejected()).single;

    final later = await change(5);
    await push();
    expect(sent(changes), [later]);

    await DriftPendingChangeRepository(db).dismiss(rejected.id);
    final last = await change(2);
    await push();
    expect(sent(changes), [last]);
    expect(await pendingEntities(), isEmpty);
  });

  test('changes with nothing held still go together in one push, in the '
      'order they were made', () async {
    final first = await change(4);
    final second = await change(5);

    await push();
    expect(sent(changes), [first, second]);
    expect(await pendingEntities(), isEmpty);
  });
}
