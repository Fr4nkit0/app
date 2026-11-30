import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/data/repositories/custody.dart';
import 'package:app/features/payments/data/repositories/customer_account.dart';
import 'package:app/features/rentals/data/repositories/product_credits.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/sync/covered_customer_cleanup.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/push/customer_rental_quantity_change_pusher.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';
import 'package:app/features/visits/data/repositories/drift_visit.repository.dart';

import '../../support/fake_http_adapter.dart';

/// Regression tests of the T12/T13 verifier findings (L26): the start's
/// quantity is frozen while it waits to be sent (D1, D1b), chained quantity
/// changes keep the rental consistent when one is refused (D2), a covered
/// customer with a pending quantity change is kept (D3), and a profile
/// action during an open visit is linked to it (T13 gap).
void main() {
  late AppDatabase db;
  late ProviderContainer container;
  final now = DateTime(2026, 11, 30, 10, 30);
  const dispenser = 'FRIO_Y_CALOR';
  final customer = Customer(
    id: 'c-1',
    name: 'Sanatorio',
    addresses: const [],
    preferences: const [],
  );

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
        rentalSubscriptionEnabledProvider.overrideWithValue(true),
        rentalDeliveriesEnabledProvider.overrideWithValue(true),
      ],
    );
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-1'),
            name: 'Sanatorio',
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
            routeId: const drift.Value('r-today'),
            route_date: '2026-11-30',
            serverId: const drift.Value(40),
          ),
        );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<List<PendingChange>> pendingOf(PendingEntity entity) async => [
    for (final c in await DriftPendingChangeRepository(db).getPending())
      if (c.entity == entity) c,
  ];

  Future<int> dispensersHeld() => Custody(db).quantityOf('c-1', dispenser);

  Future<int> unitsInFavor() async =>
      (await ProductCredits(db).watch('c-1').first)
          .where((u) => u.productId == 'water')
          .fold<int>(0, (sum, u) => sum + u.units);

  Future<int> balance() => CustomerAccount(db).balanceOf('c-1');

  Future<CustomerRentalTableData?> rentalRow() =>
      db.select(db.customerRentalTable).getSingleOrNull();

  Future<void> startRental(int quantity, {required int delivered}) => container
      .read(startRentalUseCaseProvider)
      .execute(
        customer: customer,
        productId: 'rental',
        quantity: quantity,
        dispensersDelivered: delivered,
        bidones: 0,
      );

  Future<void> changeQuantity(
    String rentalId,
    int quantity, {
    int moved = 0,
    String? visitId,
  }) => container
      .read(changeRentalQuantityUseCaseProvider)
      .execute(
        rentalId: rentalId,
        quantity: quantity,
        dispensersMoved: moved,
        visitId: visitId,
      );

  /// A rental the server knows, covering [quantity] dispensers the customer
  /// holds.
  Future<void> serverRental(int quantity) async {
    await db
        .into(db.customerRentalTable)
        .insert(
          CustomerRentalTableCompanion.insert(
            rentalId: const drift.Value('rent-1'),
            customerId: 'c-1',
            productId: 'rental',
            startedOn: const drift.Value('2026-11-05'),
            nextChargeOn: const drift.Value('2026-12-05'),
            fee: drift.Value(43000 * quantity),
            unitFee: const drift.Value(43000),
            quantity: drift.Value(quantity),
            serverId: const drift.Value(80),
          ),
        );
    await Custody(db).post('c-1', dispenser, quantity);
  }

  /// One push through the real engine and pushers; [answer] says, by wire
  /// key and the record's position in it, how the server answers. Returns
  /// the request body.
  Future<Map<String, dynamic>> push(
    String Function(String wireKey, int index) answer,
  ) async {
    late Map<String, dynamic> sent;
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = FakeHttpAdapter((options) {
        sent = Map<String, dynamic>.from(options.data as Map);
        return FakeHttpAdapter.json(200, {
          'data': {
            for (final MapEntry(key: key, value: records) in sent.entries)
              key: [
                for (final (i, r) in (records as List).indexed)
                  if (answer(key, i) == 'accepted')
                    {
                      'uuid': (r as Map)['uuid'],
                      'status': 'accepted',
                      'server_id': 80,
                      'review_reasons': const <String>[],
                    }
                  else
                    {
                      'uuid': (r as Map)['uuid'],
                      'status': 'rejected',
                      'server_id': null,
                      'review_reasons': const <String>[],
                      'error': 'Rechazado.',
                      'code': null,
                    },
              ],
          },
        });
      });
    final engine = SyncEngine(
      dio: dio,
      db: db,
      sync: SyncService(dio, db),
      now: () => now,
      rentalSubscription: true,
      rentalDeliveries: true,
    );
    try {
      await engine.push();
    } finally {
      await engine.dispose();
    }
    return sent;
  }

  group('D1: a quantity change while the start waits to be sent', () {
    /// Offline: a start of 3 for a customer holding 1 dispenser (2
    /// delivered), then a change to 5 moving 2 more.
    Future<String> startThenChange() async {
      await Custody(db).post('c-1', dispenser, 1);
      await startRental(3, delivered: 2);
      final rentalId = (await rentalRow())!.rentalId;
      await changeQuantity(rentalId, 5, moved: 2);
      return rentalId;
    }

    test('the start goes with the quantity it was made with and the change '
        'from it to the new one', () async {
      await startThenChange();
      expect(await balance(), 129000);
      expect(await unitsInFavor(), 12);
      expect(await dispensersHeld(), 5);

      final sent = await push((_, _) => 'accepted');

      final start = (sent['customer_rental_starts'] as List).single as Map;
      expect(start['quantity'], 3);
      expect(start['dispensers_delivered'], 2);
      final change =
          (sent['customer_rental_quantity_changes'] as List).single as Map;
      expect(change['quantity'], 5);
      expect(change['dispensers_moved'], 2);
      final changeRow = await db
          .select(db.customerRentalQuantityChangeTable)
          .getSingle();
      expect(changeRow.previousQuantity, 3);
      expect((await rentalRow())!.quantity, 5);
      expect(await dispensersHeld(), 5);
    });

    test('D1b: both refused take back exactly what the start and the change '
        'did', () async {
      await startThenChange();

      await push((_, _) => 'rejected');

      expect(await rentalRow(), isNull);
      expect(await unitsInFavor(), 0);
      expect(await balance(), 0);
      expect(await dispensersHeld(), 1);
    });
  });

  group('D2: chained pending changes, the first refused', () {
    Future<void> twoChanges() async {
      await serverRental(3);
      await changeQuantity('rent-1', 5);
      await changeQuantity('rent-1', 2);
    }

    test('both refused leave the rental as the server has it', () async {
      await twoChanges();

      await push((_, _) => 'rejected');

      final rental = (await rentalRow())!;
      expect((rental.quantity, rental.fee), (3, 129000));
      final changes = await db
          .select(db.customerRentalQuantityChangeTable)
          .get();
      expect(changes.every((c) => !c.enabled), isTrue);
    });

    test('the first refused and the second accepted leave the rental at the '
        'second', () async {
      await twoChanges();

      final sent = await push(
        (key, i) => key == 'customer_rental_quantity_changes' && i == 0
            ? 'rejected'
            : 'accepted',
      );

      final changes = sent['customer_rental_quantity_changes'] as List;
      expect([for (final c in changes) (c as Map)['quantity']], [5, 2]);
      final rental = (await rentalRow())!;
      expect((rental.quantity, rental.fee), (2, 86000));
    });
  });

  test('D3: a covered customer whose only pending record is a quantity '
      'change is kept', () async {
    await (db.update(db.customerTable)
          ..where((t) => t.customerId.equals('c-1')))
        .write(const CustomerTableCompanion(isCover: drift.Value(true)));
    await serverRental(3);
    await changeQuantity('rent-1', 4);

    expect(await CoveredCustomerCleanup(db, today: () => now).run(), isEmpty);
    expect(await pendingOf(PendingEntity.customerRentalQuantityChange), [
      isA<PendingChange>(),
    ]);
  });

  group('T13: the customer\'s visit of today in progress', () {
    Future<void> pendingStop() => db
        .into(db.routeStopTable)
        .insert(
          RouteStopTableCompanion.insert(
            routeStopId: const drift.Value('stop-1'),
            routeId: 'r-today',
            customerId: 'c-1',
            sequence: 1,
            scheduledAt: now,
          ),
        );

    test(
      'an open visit with something recorded in it is the visit of '
      'today; a change made from the profile waits for it to close',
      () async {
        await pendingStop();
        await serverRental(1);
        // The driver opened the visit and recorded a return in it.
        await db
            .into(db.containerMovementTable)
            .insert(
              ContainerMovementTableCompanion.insert(
                customerId: 'c-1',
                containerType: 'BIDON_20L',
                deliveredQuantity: 0,
                returnedQuantity: 1,
                createdAt: drift.Value(now),
                visitId: const drift.Value('stop-1'),
              ),
            );

        final visitId = await DriftVisitRepository(
          db,
        ).todayVisitIdFor('c-1', today: now);
        expect(visitId, 'stop-1');

        await changeQuantity('rent-1', 2, moved: 1, visitId: visitId);
        final plan = await CustomerRentalQuantityChangePusher(
          db,
          today: () => now,
        ).plan(await pendingOf(PendingEntity.customerRentalQuantityChange));
        expect(plan.records, isEmpty);
        expect(plan.rejections, isEmpty);
      },
    );

    test('a stop of today not started yet links nothing', () async {
      await pendingStop();

      expect(
        await DriftVisitRepository(db).todayVisitIdFor('c-1', today: now),
        isNull,
      );
    });
  });
}
