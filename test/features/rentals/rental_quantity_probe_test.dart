import 'dart:convert';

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
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/payments/data/repositories/customer_account.dart';
import 'package:app/features/rentals/data/repositories/product_credits.dart';
import 'package:app/features/rentals/domain/models/rental_end_reason.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/sync/covered_customer_cleanup.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/pull/customer_rental_applier.dart';
import 'package:app/features/sync/pull/pull_applier.dart';
import 'package:app/features/sync/pull/server_ids.dart';
import 'package:app/features/sync/pull/unsent.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';
import 'package:app/features/visits/data/repositories/drift_visit.repository.dart';

import '../../support/fake_http_adapter.dart';

/// Verifier probes (S14, S15, S16; L26-L28).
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

  // Server model: quantity, custody, forced rejections by record position.
  late int serverQty;
  late int serverCustody;
  late Set<String> forceReject;
  late List<Map<String, dynamic>> requests;

  setUp(() async {
    serverQty = 0;
    serverCustody = 0;
    forceReject = {};
    requests = [];
    db = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
        rentalSubscriptionEnabledProvider.overrideWithValue(true),
        rentalDeliveriesEnabledProvider.overrideWithValue(true),
      ],
    );
    for (final (id, name, sid) in [
      ('c-1', 'Sanatorio', 10),
      ('c-2', 'Otro', 11),
    ]) {
      await db
          .into(db.customerTable)
          .insert(
            CustomerTableCompanion.insert(
              customerId: drift.Value(id),
              name: name,
              serverId: drift.Value(sid),
            ),
          );
    }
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
      ('rental-2', 'Alquiler 2', 4, true, 5, 43000),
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
    for (final (id, day, sid) in [
      ('r-today', '2026-11-30', 40),
      ('r-yday', '2026-11-29', 39),
    ]) {
      await db
          .into(db.routeTable)
          .insert(
            RouteTableCompanion.insert(
              routeId: drift.Value(id),
              route_date: day,
              serverId: drift.Value(sid),
            ),
          );
    }
    await db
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
    await db
        .into(db.routeContainerLoadTable)
        .insert(
          RouteContainerLoadTableCompanion.insert(
            id: const drift.Value(1),
            routeId: 'r-today',
            containerType: dispenser,
            quantity: 10,
            type: 'load',
            loadedAt: DateTime(2026, 11, 30, 8),
          ),
        );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> closeVisit([String stop = 'stop-1']) => db
      .into(db.visitTable)
      .insert(
        VisitTableCompanion.insert(
          visitId: drift.Value('v-$stop'),
          routeStopId: stop,
          customerId: 'c-1',
          visitType: 'delivery',
          arrived_at: now,
          serverId: const drift.Value(78),
        ),
      );

  Future<int> held() => Custody(db).quantityOf('c-1', dispenser);
  Future<int> units() async => (await ProductCredits(db).watch('c-1').first)
      .where((u) => u.productId == 'water')
      .fold<int>(0, (s, u) => s + u.units);
  Future<int> balance() => CustomerAccount(db).balanceOf('c-1');
  Future<int?> truck() async => (await DriftInventoryRepository(
    db,
  ).watchTruckContainers(now, dispenser).first)?.remaining;
  Future<CustomerRentalTableData?> rental([String product = 'rental']) =>
      (db.select(
        db.customerRentalTable,
      )..where((t) => t.productId.equals(product))).getSingleOrNull();

  Future<void> start(int q, {required int delivered, String? visitId}) =>
      container
          .read(startRentalUseCaseProvider)
          .execute(
            customer: customer,
            productId: 'rental',
            quantity: q,
            dispensersDelivered: delivered,
            bidones: 0,
            visitId: visitId,
          );
  Future<void> change(String id, int q, {int moved = 0, String? visitId}) =>
      container
          .read(changeRentalQuantityUseCaseProvider)
          .execute(
            rentalId: id,
            quantity: q,
            dispensersMoved: moved,
            visitId: visitId,
          );
  Future<void> end(String id, {int returned = 0, String? visitId}) => container
      .read(endRentalUseCaseProvider)
      .execute(
        rentalId: id,
        reason: RentalEndReason.moved,
        dispensersReturned: returned,
        visitId: visitId,
      );

  Future<void> serverRental(
    int q, {
    String id = 'rent-1',
    String product = 'rental',
    int sid = 80,
  }) async {
    await db
        .into(db.customerRentalTable)
        .insert(
          CustomerRentalTableCompanion.insert(
            rentalId: drift.Value(id),
            customerId: 'c-1',
            productId: product,
            startedOn: const drift.Value('2026-11-05'),
            nextChargeOn: const drift.Value('2026-12-05'),
            fee: drift.Value(43000 * q),
            unitFee: const drift.Value(43000),
            quantity: drift.Value(q),
            serverId: drift.Value(sid),
          ),
        );
    await Custody(db).post('c-1', dispenser, q);
    serverQty = q;
    serverCustody = q;
  }

  /// Push through the engine; a fake server applying S15 rules in order.
  Future<Map<String, dynamic>> push() async {
    late Map<String, dynamic> sent;
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = FakeHttpAdapter((options) {
        sent = Map<String, dynamic>.from(options.data as Map);
        requests.add(sent);
        var startRejected = false;
        final out = <String, dynamic>{};
        for (final MapEntry(key: key, value: records) in sent.entries) {
          out[key] = [
            for (final (i, r) in (records as List).indexed)
              () {
                final m = r as Map;
                var ok = !forceReject.contains('$key#$i');
                if (key == 'customer_rental_starts') {
                  if (ok) {
                    serverQty = m['quantity'] as int;
                    serverCustody += m['dispensers_delivered'] as int;
                  } else {
                    startRejected = true;
                  }
                } else if (key == 'customer_rental_quantity_changes') {
                  final q = m['quantity'] as int;
                  final moved = m['dispensers_moved'] as int;
                  if (startRejected || serverQty == 0) ok = false;
                  if (q == serverQty) ok = false;
                  if (moved > (q - serverQty).abs()) ok = false;
                  if (ok) {
                    serverCustody += q > serverQty ? moved : -moved;
                    serverQty = q;
                  }
                }
                return ok
                    ? {
                        'uuid': m['uuid'],
                        'status': 'accepted',
                        'server_id': 80,
                        'review_reasons': const <String>[],
                      }
                    : {
                        'uuid': m['uuid'],
                        'status': 'rejected',
                        'server_id': null,
                        'review_reasons': const <String>[],
                        'error': 'Rechazado.',
                        'code': null,
                      };
              }(),
          ];
        }
        return FakeHttpAdapter.json(200, {'data': out});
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

  Future<void> pullRental(int q) async {
    final ctx = PullContext(
      unsent: await Unsent.load(db),
      ids: ServerIds.stored(db),
    );
    await CustomerRentalApplier(db).applyChanges({
      'customer_rentals': [
        {
          'id': 80,
          'customer_id': 10,
          'product_id': 3,
          'started_on': '2026-11-30',
          'next_charge_on': '2026-12-30',
          'quantity': q,
          'fee': '${43000 * q}.00',
          'unit_fee': '43000.00',
          'enabled': true,
        },
      ],
    }, ctx);
  }

  group('D1', () {
    Future<String> startThenChange({
      bool legacy = false,
      int to = 5,
      int moved = 2,
    }) async {
      await Custody(db).post('c-1', dispenser, 1);
      serverCustody = 1;
      await start(3, delivered: 2, visitId: 'stop-1');
      final id = (await rental())!.rentalId;
      if (legacy) {
        final row =
            await (db.select(db.pendingChangeTable)..where(
                  (t) => t.entity.equals(
                    PendingEntity.customerRentalStart.wireName,
                  ),
                ))
                .getSingle();
        final p = jsonDecode(row.payload!) as Map<String, dynamic>
          ..remove('quantity')
          ..remove('firstFee');
        await (db.update(
          db.pendingChangeTable,
        )..where((t) => t.pendingChangeId.equals(row.pendingChangeId))).write(
          PendingChangeTableCompanion(payload: drift.Value(jsonEncode(p))),
        );
      }
      await change(id, to, moved: moved, visitId: 'stop-1');
      await closeVisit();
      return id;
    }

    for (final legacy in [false, true]) {
      test(
        'legacy=$legacy all accepted: start body frozen, pull no double count',
        () async {
          await startThenChange(legacy: legacy);
          expect(await truck(), 6);
          final sent = await push();
          final s = (sent['customer_rental_starts'] as List).single as Map;
          expect(
            (s['quantity'], s['dispensers_delivered'], s['visit_id']),
            (3, 2, 78),
          );
          final c =
              (sent['customer_rental_quantity_changes'] as List).single as Map;
          expect(
            (c['quantity'], c['dispensers_moved'], c['visit_id']),
            (5, 2, 78),
          );
          await pullRental(serverQty);
          await CustomerAccount(db).reconcile('c-1', 129000);
          await ProductCredits(db).reconcile('c-1', 'water', 12);
          await Custody(db).reconcile('c-1', dispenser, serverCustody);
          final r = (await rental())!;
          expect((r.quantity, r.fee), (5, 215000));
          expect(
            (await balance(), await units(), await held(), await truck()),
            (129000, 12, 5, 6),
          );
        },
      );

      test('legacy=$legacy both rejected: back to pre-start', () async {
        await startThenChange(legacy: legacy);
        forceReject.add('customer_rental_starts#0');
        await push();
        expect(await rental(), isNull);
        expect(
          (await balance(), await units(), await held(), await truck()),
          (0, 0, 1, 10),
        );
      });

      test('legacy=$legacy start accepted, change rejected', () async {
        await startThenChange(legacy: legacy);
        forceReject.add('customer_rental_quantity_changes#0');
        await push();
        final r = (await rental())!;
        expect((r.quantity, r.fee, r.serverId), (3, 129000, 80));
        expect(
          (await balance(), await units(), await held(), await truck()),
          (129000, 12, 3, 8),
        );
      });

      test(
        'legacy=$legacy down change while start pending, both rejected',
        () async {
          await startThenChange(legacy: legacy, to: 1, moved: 2);
          expect((await held(), await truck()), (1, 10));
          forceReject.add('customer_rental_starts#0');
          final sent = await push();
          final s = (sent['customer_rental_starts'] as List).single as Map;
          expect((s['quantity'], s['dispensers_delivered']), (3, 2));
          expect(await rental(), isNull);
          expect(
            (await balance(), await units(), await held(), await truck()),
            (0, 0, 1, 10),
          );
        },
      );
    }

    test('chained 3->5->2 while start pending, all rejected', () async {
      await Custody(db).post('c-1', dispenser, 1);
      await start(3, delivered: 2);
      final id = (await rental())!.rentalId;
      await change(id, 5, moved: 2);
      await change(id, 2, moved: 3);
      forceReject.add('customer_rental_starts#0');
      final sent = await push();
      expect(
        ((sent['customer_rental_starts'] as List).single as Map)['quantity'],
        3,
      );
      expect(await rental(), isNull);
      expect((await balance(), await units(), await held()), (0, 0, 1));
    });
  });

  group('D2 chained 3->5->2 against a server model', () {
    for (final pattern in [
      <int>{0},
      <int>{1},
      <int>{0, 1},
      <int>{},
    ]) {
      for (final moves in [(0, 0), (2, 3), (1, 1)]) {
        test('rejected=$pattern moves=$moves', () async {
          await serverRental(3);
          await change('rent-1', 5, moved: moves.$1);
          await change('rent-1', 2, moved: moves.$2);
          for (final i in pattern) {
            forceReject.add('customer_rental_quantity_changes#$i');
          }
          await push();
          final r = (await rental())!;
          expect(
            (r.quantity, r.fee, await held()),
            (serverQty, 43000 * serverQty, serverCustody),
          );
          await pullRental(serverQty);
          await Custody(db).reconcile('c-1', dispenser, serverCustody);
          final r2 = (await rental())!;
          expect(
            (r2.quantity, r2.fee, await held()),
            (serverQty, 43000 * serverQty, serverCustody),
          );
        });
      }
    }

    test('three changes 3->5->2->4, middle rejected', () async {
      await serverRental(3);
      await change('rent-1', 5);
      await change('rent-1', 2);
      await change('rent-1', 4);
      forceReject.add('customer_rental_quantity_changes#1');
      await push();
      final r = (await rental())!;
      expect((r.quantity, r.fee), (serverQty, 43000 * serverQty));
    });

    test(
      '3->5 held by open visit, then 5->2 from profile; both rejected',
      () async {
        await serverRental(3);
        await change('rent-1', 5, moved: 2, visitId: 'stop-1');
        await change('rent-1', 2);
        final first = await push().catchError((_) => <String, dynamic>{});
        expect(first['customer_rental_quantity_changes'], isNull);
        await closeVisit();
        forceReject.addAll({
          'customer_rental_quantity_changes#0',
          'customer_rental_quantity_changes#1',
        });
        await push();
        final r = (await rental())!;
        expect((r.quantity, r.fee, await held()), (3, 129000, 3));
      },
    );
  });

  group('D3', () {
    test(
      'covered customer with only a rejected quantity change is kept',
      () async {
        await (db.update(db.customerTable)
              ..where((t) => t.customerId.equals('c-1')))
            .write(const CustomerTableCompanion(isCover: drift.Value(true)));
        await (db.delete(db.routeStopTable)).go();
        await serverRental(3);
        await change('rent-1', 4);
        forceReject.add('customer_rental_quantity_changes#0');
        await push();
        expect(
          (await DriftPendingChangeRepository(db).getRejected()).length,
          1,
        );
        expect(
          await CoveredCustomerCleanup(db, today: () => now).run(),
          isEmpty,
        );
        // dismissed -> forgotten
        await DriftPendingChangeRepository(db).dismiss(
          (await DriftPendingChangeRepository(db).getRejected()).single.id,
        );
        expect(await CoveredCustomerCleanup(db, today: () => now).run(), [
          'c-1',
        ]);
      },
    );
  });

  group('T13', () {
    Future<void> movement(String customerId, String stop) => db
        .into(db.containerMovementTable)
        .insert(
          ContainerMovementTableCompanion.insert(
            customerId: customerId,
            containerType: 'BIDON_20L',
            deliveredQuantity: 0,
            returnedQuantity: 1,
            createdAt: drift.Value(now),
            visitId: drift.Value(stop),
          ),
        );
    Future<void> stop(String id, String route, String customerId) => db
        .into(db.routeStopTable)
        .insert(
          RouteStopTableCompanion.insert(
            routeStopId: drift.Value(id),
            routeId: route,
            customerId: customerId,
            sequence: 2,
            scheduledAt: now,
          ),
        );
    Future<String?> today() =>
        DriftVisitRepository(db).todayVisitIdFor('c-1', today: now);

    test('another customer\'s open stop is never picked', () async {
      await stop('stop-o', 'r-today', 'c-2');
      await movement('c-2', 'stop-o');
      expect(await today(), isNull);
    });
    test('yesterday\'s pending stop with activity is never picked', () async {
      await stop('stop-y', 'r-yday', 'c-1');
      await movement('c-1', 'stop-y');
      expect(await today(), isNull);
    });
    test('just opened stop links nothing', () async {
      expect(await today(), isNull);
    });
    test('open stop beats a closed visit of today', () async {
      await stop('stop-c', 'r-today', 'c-1');
      await closeVisit('stop-c');
      expect(await today(), 'stop-c');
      await movement('c-1', 'stop-1');
      expect(await today(), 'stop-1');
    });
    test(
      'profile start + ending during open visit wait, then go with visit ref',
      () async {
        await movement('c-1', 'stop-1');
        final v = await today();
        expect(v, 'stop-1');
        await Custody(db).post('c-1', dispenser, 0);
        await start(2, delivered: 2, visitId: v);
        final id = (await rental())!.rentalId;
        await end(id, returned: 2, visitId: await today());
        final s1 = await push().catchError((_) => <String, dynamic>{});
        expect(s1['customer_rental_starts'], isNull);
        expect(s1['customer_rental_endings'], isNull);
        await closeVisit();
        final s2 = await push();
        expect(
          ((s2['customer_rental_starts'] as List).single as Map)['visit_id'],
          78,
        );
        expect(
          ((s2['customer_rental_endings'] as List).single as Map)['visit_id'],
          78,
        );
        expect(
          ((s2['customer_rental_endings'] as List).single
              as Map)['dispensers_returned'],
          2,
        );
      },
    );
  });

  group('Order', () {
    test(
      'start held by open visit; profile change + ending of the same rental wait; another rental goes',
      () async {
        await serverRental(1, id: 'rent-2', product: 'rental-2', sid: 81);
        await start(3, delivered: 2, visitId: 'stop-1');
        // make the stop look open (start with 0 delivered has no movement)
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
        final id = (await rental())!.rentalId;
        await change(id, 4);
        await change('rent-2', 2);
        await end(id);
        final s1 = await push();
        expect(s1['customer_rental_starts'], isNull);
        expect((s1['customer_rental_quantity_changes'] as List).length, 1);
        expect(
          ((s1['customer_rental_quantity_changes'] as List).single
              as Map)['quantity'],
          2,
        );
        expect(s1['customer_rental_endings'], isNull);
        await closeVisit();
        final s2 = await push();
        expect(
          s2.keys.toList(),
          containsAllInOrder([
            'customer_rental_starts',
            'customer_rental_quantity_changes',
            'customer_rental_endings',
          ]),
        );
        expect(
          ((s2['customer_rental_starts'] as List).single as Map)['quantity'],
          3,
        );
        expect(
          ((s2['customer_rental_quantity_changes'] as List).single
              as Map)['quantity'],
          4,
        );
        expect((s2['customer_rental_endings'] as List).length, 1);
        expect(await DriftPendingChangeRepository(db).getPending(), isEmpty);
      },
    );

    test('rejected start does not block later records forever', () async {
      await start(3, delivered: 3);
      final id = (await rental())!.rentalId;
      await change(id, 4);
      forceReject.add('customer_rental_starts#0');
      await push();
      expect(await DriftPendingChangeRepository(db).getPending(), isEmpty);
    });
  });

  group('Advisory probes', () {
    test(
      'ADV-a: start with nothing moved in an open visit is not detected as open',
      () async {
        await Custody(db).post('c-1', dispenser, 3);
        await start(3, delivered: 0, visitId: 'stop-1');
        expect(
          await DriftVisitRepository(db).todayVisitIdFor('c-1', today: now),
          isNull,
        );
      },
    );
    test(
      'ADV-b: change made while start pending, start accepted, change held: fee shown',
      () async {
        await Custody(db).post('c-1', dispenser, 1);
        await start(3, delivered: 2);
        final id = (await rental())!.rentalId;
        await change(id, 5, moved: 2, visitId: 'stop-1');
        final sent = await push();
        expect(sent['customer_rental_quantity_changes'], isNull);
        await pullRental(3);
        final r = (await rental())!;
        // ignore: avoid_print
        print('ADV-b rental quantity=${r.quantity} fee=${r.fee}');
      },
    );
  });
}
