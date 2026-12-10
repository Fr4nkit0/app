import 'dart:convert';

import '../../../../support/seed_customers.dart';
import 'package:drift/native.dart';
import 'package:drift/drift.dart' as drift;
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/route/data/repositories/drift_route_repository.dart';
import 'package:app/features/route/data/repositories/route.repository.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/pull/pull_applier.dart';
import 'package:app/features/sync/pull/server_ids.dart';
import 'package:app/features/sync/pull/stop_applier.dart';
import 'package:app/features/sync/pull/unsent.dart';
import 'package:app/features/visits/domain/reschedule_time.dart';

void main() {
  late AppDatabase db;
  late RouteRepository sut;

  final todayStr = _dateOnly(DateTime.now());
  final yesterdayStr = _dateOnly(
    DateTime.now().subtract(const Duration(days: 1)),
  );

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    sut = DriftRouteRepository(db);
    // A fresh database is empty; seed mock-customer-1..4 with a primary
    // address each (mock-addr-1..4) explicitly.
    await seedTestCustomers(db);
  });

  tearDown(() async {
    await db.close();
  });

  // ─── Helpers ────────────────────────────────────────────────────────────────

  Future<void> insertRoute(String routeId, String dateStr) async {
    await db
        .into(db.routeTable)
        .insert(
          RouteTableCompanion.insert(
            routeId: drift.Value(routeId),
            route_date: dateStr,
          ),
        );
  }

  Future<void> insertStop({
    required String stopId,
    required String routeId,
    required String customerId,
    int sequence = 1,
    int? position,
    String status = 'pending',
    required DateTime scheduledAt,
    String? scheduledTime,
    String? addressId,
  }) async {
    await db
        .into(db.routeStopTable)
        .insert(
          RouteStopTableCompanion.insert(
            routeStopId: drift.Value(stopId),
            routeId: routeId,
            customerId: customerId,
            sequence: sequence,
            position: drift.Value(position),
            scheduledTime: drift.Value(scheduledTime),
            status: drift.Value(status),
            scheduledAt: scheduledAt,
            customerAddressId: drift.Value(addressId),
          ),
        );
  }

  Future<void> insertBalance(String customerId, int balance) async {
    await db
        .into(db.customerBalanceTable)
        .insertOnConflictUpdate(
          CustomerBalanceTableCompanion.insert(
            customerId: customerId,
            currentBalance: drift.Value(balance),
          ),
        );
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Scenario A2 — watchDayStops returns today's stops
  // ──────────────────────────────────────────────────────────────────────────

  group('watchDayStops — today filter', () {
    test('returns 4 RouteStop objects for today route', () async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      for (var i = 1; i <= 4; i++) {
        await insertStop(
          stopId: 'stop-t$i',
          routeId: 'route-today',
          customerId: 'mock-customer-$i',
          sequence: i,
          scheduledAt: DateTime(now.year, now.month, now.day, 8 + i, 0),
        );
      }

      final stops = await sut.watchDayStops().first;
      expect(stops.length, 4);
    });

    test(
      'each RouteStop has a non-null customer with the correct name',
      () async {
        await insertRoute('route-today', todayStr);
        final now = DateTime.now();
        await insertStop(
          stopId: 'stop-t1',
          routeId: 'route-today',
          customerId: 'mock-customer-1',
          sequence: 1,
          scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
        );

        final stops = await sut.watchDayStops().first;
        expect(stops.first.customer, isNotNull);
        expect(stops.first.customer.name, 'José García');
      },
    );

    test('RouteStop has NO visitType field (compile-time guarantee)', () async {
      // If RouteStop had visitType this test would fail to compile.
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      await insertStop(
        stopId: 'stop-t1',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        sequence: 1,
        scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
      );

      final stops = await sut.watchDayStops().first;
      final stop = stops.first;
      // RouteStop fields: id, customer, status, scheduledAt — NO visitType.
      expect(stop.id, isNotNull);
      expect(stop.customer, isNotNull);
      expect(stop.status, isNotNull);
      expect(stop.scheduledAt, isNotNull);
    });

    test(
      'debtAmount hydrated from CustomerBalanceTable (positive balance)',
      () async {
        await insertRoute('route-today', todayStr);
        await insertBalance('mock-customer-1', 1200);
        final now = DateTime.now();
        await insertStop(
          stopId: 'stop-t1',
          routeId: 'route-today',
          customerId: 'mock-customer-1',
          sequence: 1,
          scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
        );

        final stops = await sut.watchDayStops().first;
        expect(stops.first.customer.debtAmount, 1200.0);
      },
    );

    test('debtAmount is 0 when balance is negative (credit)', () async {
      await insertRoute('route-today', todayStr);
      await insertBalance('mock-customer-1', -500);
      final now = DateTime.now();
      await insertStop(
        stopId: 'stop-t1',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        sequence: 1,
        scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
      );

      final stops = await sut.watchDayStops().first;
      expect(stops.first.customer.debtAmount, 0.0);
    });

    test('debtAmount is 0 when no balance row exists', () async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      await insertStop(
        stopId: 'stop-t1',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        sequence: 1,
        scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
      );

      final stops = await sut.watchDayStops().first;
      expect(stops.first.customer.debtAmount, 0.0);
    });

    test('primary address is mapped from the seeded customer address', () async {
      // mock-customer-1 has mock-addr-1 ('Av. San Martín 1300') seeded as primary.
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      await insertStop(
        stopId: 'stop-t1',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        sequence: 1,
        scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
      );

      final stops = await sut.watchDayStops().first;
      expect(stops.first.customer.addresses.length, 1);
      expect(
        stops.first.customer.addresses.first.street,
        'Av. San Martín 1300',
      );
      expect(stops.first.customer.addresses.first.isPrimary, isTrue);
    });

    group('stop address', () {
      Future<void> insertSecondAddress({bool enabled = true}) => db
          .into(db.customerAddressTable)
          .insert(
            CustomerAddressTableCompanion.insert(
              addressId: const drift.Value('addr-second'),
              customerId: const drift.Value('mock-customer-1'),
              street: const drift.Value('Mitre 55'),
              neighborhood: const drift.Value('Barrio Güemes'),
              enabled: drift.Value(enabled),
            ),
          );

      Future<RouteStop> stopAt(String? addressId) async {
        await insertRoute('route-today', todayStr);
        final now = DateTime.now();
        await insertStop(
          stopId: 'stop-t1',
          routeId: 'route-today',
          customerId: 'mock-customer-1',
          scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
          addressId: addressId,
        );
        return (await sut.watchDayStops().first).single;
      }

      test('shows the stop address when it is not the primary one', () async {
        await insertSecondAddress();

        final stop = await stopAt('addr-second');

        expect(stop.customer.addresses, hasLength(1));
        expect(stop.customer.addresses.single.id, 'addr-second');
        expect(stop.customer.addresses.single.street, 'Mitre 55');
        expect(stop.customer.addresses.single.neighborhood, 'Barrio Güemes');
        expect(stop.customer.addresses.single.isPrimary, isFalse);
      });

      test(
        'falls back to the primary address without a stop address',
        () async {
          await insertSecondAddress();

          final stop = await stopAt(null);

          expect(stop.customer.addresses.single.id, 'mock-addr-1');
          expect(stop.customer.addresses.single.isPrimary, isTrue);
        },
      );

      test('falls back to the primary address when the stop address is '
          'disabled or missing', () async {
        await insertSecondAddress(enabled: false);

        final stop = await stopAt('addr-second');

        expect(stop.customer.addresses.single.id, 'mock-addr-1');
        expect(stop.customer.addresses.single.isPrimary, isTrue);
      });
    });

    test('exposes the cover mark and the owner driver of the stop', () async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      await insertStop(
        stopId: 'stop-cover',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
      );
      await insertStop(
        stopId: 'stop-own',
        routeId: 'route-today',
        customerId: 'mock-customer-2',
        sequence: 2,
        scheduledAt: DateTime(now.year, now.month, now.day, 10, 0),
      );
      await (db.update(
        db.routeStopTable,
      )..where((t) => t.routeStopId.equals('stop-cover'))).write(
        const RouteStopTableCompanion(
          isCover: drift.Value(true),
          coveredDriverName: drift.Value('Pedro'),
        ),
      );

      final stops = await sut.watchDayStops().first;
      final cover = stops.firstWhere((s) => s.id == 'stop-cover');
      final own = stops.firstWhere((s) => s.id == 'stop-own');
      expect(cover.isCover, isTrue);
      expect(cover.coveredDriverName, 'Pedro');
      expect(own.isCover, isFalse);
      expect(own.coveredDriverName, isNull);
    });

    test(
      'a covered customer, hidden from Clientes, still shows on the route',
      () async {
        await insertRoute('route-today', todayStr);
        final now = DateTime.now();
        await insertStop(
          stopId: 'stop-cover',
          routeId: 'route-today',
          customerId: 'mock-customer-1',
          scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
        );
        await (db.update(db.customerTable)
              ..where((t) => t.customerId.equals('mock-customer-1')))
            .write(const CustomerTableCompanion(isCover: drift.Value(true)));

        final stops = await sut.watchDayStops().first;
        expect(stops.single.id, 'stop-cover');
        expect(stops.single.customer.id, 'mock-customer-1');
      },
    );
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Scenario A3 — empty when no route for today
  // ──────────────────────────────────────────────────────────────────────────

  group('watchDayStops — date filter', () {
    test('returns empty list when route_date is yesterday', () async {
      await insertRoute('route-yesterday', yesterdayStr);
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      await insertStop(
        stopId: 'stop-y1',
        routeId: 'route-yesterday',
        customerId: 'mock-customer-1',
        sequence: 1,
        scheduledAt: yesterday,
      );

      final stops = await sut.watchDayStops().first;
      expect(stops, isEmpty);
    });

    test('returns empty list when no routes exist at all', () async {
      final stops = await sut.watchDayStops().first;
      expect(stops, isEmpty);
    });
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Ordering: pending-first, then scheduledAt asc
  // ──────────────────────────────────────────────────────────────────────────

  group('watchDayStops — ordering', () {
    test('pending stops appear before done stops', () async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      // done stop has earlier scheduledAt; pending has later — pending must still come first.
      await insertStop(
        stopId: 'stop-done',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        sequence: 1,
        status: 'done',
        scheduledAt: DateTime(now.year, now.month, now.day, 8, 0),
      );
      await insertStop(
        stopId: 'stop-pending',
        routeId: 'route-today',
        customerId: 'mock-customer-2',
        sequence: 2,
        status: 'pending',
        scheduledAt: DateTime(now.year, now.month, now.day, 10, 0),
      );

      final stops = await sut.watchDayStops().first;
      expect(stops.first.id, 'stop-pending');
      expect(stops.last.id, 'stop-done');
    });

    test('among pending stops, earlier scheduledAt comes first', () async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      await insertStop(
        stopId: 'stop-late',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        sequence: 1,
        scheduledAt: DateTime(now.year, now.month, now.day, 11, 0),
      );
      await insertStop(
        stopId: 'stop-early',
        routeId: 'route-today',
        customerId: 'mock-customer-2',
        sequence: 2,
        scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
      );

      final stops = await sut.watchDayStops().first;
      expect(stops.first.id, 'stop-early');
      expect(stops.last.id, 'stop-late');
    });

    test('the route position wins over the scheduled time', () async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      await insertStop(
        stopId: 'stop-early',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        sequence: 1,
        position: 2,
        scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
      );
      await insertStop(
        stopId: 'stop-late',
        routeId: 'route-today',
        customerId: 'mock-customer-2',
        sequence: 2,
        position: 1,
        scheduledAt: DateTime(now.year, now.month, now.day, 11, 0),
      );

      final stops = await sut.watchDayStops().first;
      expect(stops.map((s) => s.id), ['stop-late', 'stop-early']);
    });

    test('stops without position go after the positioned ones, by time '
        'and then download order', () async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      await insertStop(
        stopId: 'stop-b',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        sequence: 1,
        scheduledAt: DateTime(now.year, now.month, now.day, 8, 0),
      );
      await insertStop(
        stopId: 'stop-a',
        routeId: 'route-today',
        customerId: 'mock-customer-2',
        sequence: 2,
        scheduledAt: DateTime(now.year, now.month, now.day, 8, 0),
      );
      await insertStop(
        stopId: 'stop-early',
        routeId: 'route-today',
        customerId: 'mock-customer-3',
        sequence: 3,
        scheduledAt: DateTime(now.year, now.month, now.day, 7, 0),
      );
      await insertStop(
        stopId: 'stop-positioned',
        routeId: 'route-today',
        customerId: 'mock-customer-4',
        sequence: 4,
        position: 5,
        scheduledAt: DateTime(now.year, now.month, now.day, 12, 0),
      );

      final stops = await sut.watchDayStops().first;
      expect(stops.map((s) => s.id), [
        'stop-positioned',
        'stop-early',
        'stop-b',
        'stop-a',
      ]);
    });

    test(
      'a stop without position nor time goes after the timed ones',
      () async {
        await insertRoute('route-today', todayStr);
        final now = DateTime.now();
        // Without a time, the stop is scheduled at the start of the day.
        await insertStop(
          stopId: 'stop-untimed',
          routeId: 'route-today',
          customerId: 'mock-customer-1',
          sequence: 1,
          scheduledAt: DateTime(now.year, now.month, now.day),
        );
        await insertStop(
          stopId: 'stop-timed',
          routeId: 'route-today',
          customerId: 'mock-customer-2',
          sequence: 2,
          scheduledAt: DateTime(now.year, now.month, now.day, 10, 0),
          scheduledTime: '10:00:00',
        );

        final stops = await sut.watchDayStops().first;
        expect(stops.map((s) => s.id), ['stop-timed', 'stop-untimed']);
      },
    );

    test('a reorder leaves the unlisted stops without time after the timed '
        'ones', () async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      await insertStop(
        stopId: 'stop-listed',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        sequence: 1,
        scheduledAt: DateTime(now.year, now.month, now.day, 12, 0),
        scheduledTime: '12:00:00',
      );
      await insertStop(
        stopId: 'stop-untimed',
        routeId: 'route-today',
        customerId: 'mock-customer-2',
        sequence: 2,
        scheduledAt: DateTime(now.year, now.month, now.day),
      );
      await insertStop(
        stopId: 'stop-timed',
        routeId: 'route-today',
        customerId: 'mock-customer-3',
        sequence: 3,
        scheduledAt: DateTime(now.year, now.month, now.day, 10, 0),
        scheduledTime: '10:00:00',
      );

      await sut.reorderDayStops(['stop-listed']);

      final stops = await sut.watchDayStops().first;
      expect(stops.map((s) => s.id), [
        'stop-listed',
        'stop-timed',
        'stop-untimed',
      ]);
    });

    test('a done stop stays after the pending ones even with a lower '
        'position', () async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      await insertStop(
        stopId: 'stop-done',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        position: 1,
        status: 'done',
        scheduledAt: DateTime(now.year, now.month, now.day, 8, 0),
      );
      await insertStop(
        stopId: 'stop-pending',
        routeId: 'route-today',
        customerId: 'mock-customer-2',
        sequence: 2,
        position: 2,
        scheduledAt: DateTime(now.year, now.month, now.day, 8, 0),
      );

      final stops = await sut.watchDayStops().first;
      expect(stops.map((s) => s.id), ['stop-pending', 'stop-done']);
    });
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Scenario A4 — markStop
  // ──────────────────────────────────────────────────────────────────────────

  group('markStop', () {
    test('sets status to done and non-null visitedAt', () async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      await insertStop(
        stopId: 'stop-1',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        sequence: 1,
        scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
      );

      await sut.markStop('stop-1', StopStatus.done);

      final row = await (db.select(
        db.routeStopTable,
      )..where((t) => t.routeStopId.equals('stop-1'))).getSingle();
      expect(row.status, 'done');
      expect(row.visitedAt, isNotNull);
    });

    test('does not modify VisitTable', () async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      await insertStop(
        stopId: 'stop-1',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        sequence: 1,
        scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
      );

      await sut.markStop('stop-1', StopStatus.done);

      final visits = await db.select(db.visitTable).get();
      expect(visits, isEmpty);
    });

    test('sets absent status correctly', () async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      await insertStop(
        stopId: 'stop-1',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        sequence: 1,
        scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
      );

      await sut.markStop('stop-1', StopStatus.absent);

      final row = await (db.select(
        db.routeStopTable,
      )..where((t) => t.routeStopId.equals('stop-1'))).getSingle();
      expect(row.status, 'absent');
      expect(row.visitedAt, isNotNull);
    });

    test('stream re-emits after markStop with updated status', () async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      await insertStop(
        stopId: 'stop-1',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        sequence: 1,
        scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
      );

      final emissions = <List<RouteStop>>[];
      final sub = sut.watchDayStops().listen(emissions.add);
      addTearDown(sub.cancel);

      await Future.delayed(const Duration(milliseconds: 30));
      expect(emissions.last.first.status, StopStatus.pending);

      await sut.markStop('stop-1', StopStatus.done);
      await Future.delayed(const Duration(milliseconds: 30));

      expect(emissions.last.first.status, StopStatus.done);
    });
  });

  group('reorderDayStops', () {
    test('numbers the stops of the route in the given order, the unlisted '
        'ones after them, and queues one snapshot of the route', () async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      for (final (id, customer, sequence) in [
        ('stop-1', 'mock-customer-1', 1),
        ('stop-2', 'mock-customer-2', 2),
        ('stop-3', 'mock-customer-3', 3),
      ]) {
        await insertStop(
          stopId: id,
          routeId: 'route-today',
          customerId: customer,
          sequence: sequence,
          position: sequence,
          scheduledAt: DateTime(now.year, now.month, now.day, 8, 0),
        );
      }

      await sut.reorderDayStops(['stop-3', 'stop-1']);

      final rows = await (db.select(
        db.routeStopTable,
      )..orderBy([(t) => drift.OrderingTerm.asc(t.position)])).get();
      expect(rows.map((r) => (r.routeStopId, r.position)), [
        ('stop-3', 1),
        ('stop-1', 2),
        ('stop-2', 3),
      ]);
      final stops = await sut.watchDayStops().first;
      expect(stops.map((s) => s.id), ['stop-3', 'stop-1', 'stop-2']);

      final queued = await db.select(db.pendingChangeTable).get();
      expect(queued, hasLength(1));
      expect(queued.single.entity, 'route_stop_order');
      expect(queued.single.entityId, 'route-today');
      expect(queued.single.action, 'update');
      expect(
        queued.single.payload,
        allOf(
          contains('"stops":["stop-3","stop-1","stop-2"]'),
          contains('"uuid":"'),
        ),
      );
    });

    test('queues whether the order also applies to the coming same '
        'weekdays', () async {
      await insertRoute('route-today', todayStr);
      await insertStop(
        stopId: 'stop-1',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        scheduledAt: DateTime.now(),
      );

      await sut.reorderDayStops(['stop-1']);
      await sut.reorderDayStops(['stop-1'], applyToTemplate: true);

      final queued = await (db.select(
        db.pendingChangeTable,
      )..orderBy([(t) => drift.OrderingTerm.asc(t.pendingChangeId)])).get();
      expect(queued.map((c) => c.payload), [
        contains('"applyToTemplate":false'),
        contains('"applyToTemplate":true'),
      ]);
    });

    test('an unknown stop changes nothing and queues nothing', () async {
      await insertRoute('route-today', todayStr);
      await insertStop(
        stopId: 'stop-1',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        position: 1,
        scheduledAt: DateTime.now(),
      );

      await sut.reorderDayStops(['missing']);

      expect((await db.select(db.routeStopTable).getSingle()).position, 1);
      expect(await db.select(db.pendingChangeTable).get(), isEmpty);
    });
  });

  group('rescheduleStop', () {
    test(
      'adds a stop of the same customer to today\'s route at the chosen time, linked to the original, which shows as rescheduled',
      () async {
        await insertRoute('route-today', todayStr);
        final now = DateTime.now();
        final original = DateTime(now.year, now.month, now.day, 9, 0);
        await insertStop(
          stopId: 'stop-1',
          routeId: 'route-today',
          customerId: 'mock-customer-1',
          sequence: 1,
          scheduledAt: original,
          scheduledTime: '09:00:00',
        );
        final at = DateTime(now.year, now.month, now.day, 16, 30);

        final newId = await sut.rescheduleStop('stop-1', at);

        final stops = await sut.watchDayStops().first;
        final created = stops.singleWhere((s) => s.id == newId);
        expect(created.status, StopStatus.pending);
        expect(created.customer.id, 'mock-customer-1');
        expect(created.scheduledAt, at);
        expect(created.hasScheduledTime, isTrue);
        expect(created.rescheduledFromStopId, 'stop-1');
        expect(created.rescheduledFromAt, original);
        // The replacement takes the original's place in the list (S2).
        expect(stops.map((s) => s.id), [newId]);
        final row = await (db.select(
          db.routeStopTable,
        )..where((t) => t.routeStopId.equals(newId))).getSingle();
        expect(row.routeId, 'route-today');
        expect(row.scheduledTime, '16:30:00');
        final old = await (db.select(
          db.routeStopTable,
        )..where((t) => t.routeStopId.equals('stop-1'))).getSingle();
        expect(old.status, StopStatus.rescheduled.name);
      },
    );

    test('the replacement carries no time it was rescheduled to, only its '
        'own time and the one it came from', () async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      final original = DateTime(now.year, now.month, now.day, 9, 0);
      await insertStop(
        stopId: 'stop-1',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        scheduledAt: original,
        scheduledTime: '09:00:00',
      );
      final at = DateTime(now.year, now.month, now.day, 16, 30);

      await sut.rescheduleStop('stop-1', at);

      final replacement = (await sut.watchDayStops().first).single;
      expect(replacement.rescheduledToAt, isNull);
      expect(replacement.scheduledAt, at);
      expect(replacement.rescheduledFromAt, original);
    });

    test('without a time adds a replacement with no time on the route day, '
        'in the original place, queued with a null time (S4)', () async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      final original = DateTime(now.year, now.month, now.day, 9, 0);
      await insertStop(
        stopId: 'stop-1',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        scheduledAt: original,
        scheduledTime: '09:00:00',
      );

      final newId = await sut.rescheduleStop('stop-1', null);

      final stops = await sut.watchDayStops().first;
      expect(stops.map((s) => s.id), [newId]);
      final created = stops.single;
      expect(created.status, StopStatus.pending);
      expect(created.hasScheduledTime, isFalse);
      expect(created.timeLabel, isNull);
      expect(created.rescheduledFromStopId, 'stop-1');
      expect(created.rescheduledFromAt, original);
      final row = await (db.select(
        db.routeStopTable,
      )..where((t) => t.routeStopId.equals(newId))).getSingle();
      expect(row.scheduledTime, isNull);
      // The route day at midnight, as a stop pulled without a time.
      expect(row.scheduledAt, DateTime(now.year, now.month, now.day));
      final old = await (db.select(
        db.routeStopTable,
      )..where((t) => t.routeStopId.equals('stop-1'))).getSingle();
      expect(old.status, StopStatus.rescheduled.name);
      final queued = (await db.select(db.pendingChangeTable).get()).singleWhere(
        (c) => c.entityId == newId,
      );
      expect(queued.action, PendingAction.insert.name);
      expect(jsonDecode(queued.payload!), {
        'routeStopId': newId,
        'rescheduledFromStopId': 'stop-1',
        'scheduledTime': null,
      });
    });

    test('with a time queues the same payload as before (S4)', () async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      await insertStop(
        stopId: 'stop-1',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
      );

      final newId = await sut.rescheduleStop(
        'stop-1',
        DateTime(now.year, now.month, now.day, 16, 30),
      );

      final queued = (await db.select(db.pendingChangeTable).get()).singleWhere(
        (c) => c.entityId == newId,
      );
      expect(jsonDecode(queued.payload!), {
        'routeStopId': newId,
        'rescheduledFromStopId': 'stop-1',
        'scheduledTime': '16:30:00',
      });
    });

    test('a stop rescheduled again from a replacement without a time names '
        'no time it came from (S4)', () async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      await insertStop(
        stopId: 'stop-1',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
        scheduledTime: '09:00:00',
      );

      final firstId = await sut.rescheduleStop('stop-1', null);
      final secondId = await sut.rescheduleStop(
        firstId,
        DateTime(now.year, now.month, now.day, 18, 0),
      );

      final stops = await sut.watchDayStops().first;
      final second = stops.singleWhere((s) => s.id == secondId);
      expect(second.rescheduledFromStopId, firstId);
      expect(second.rescheduledFromAt, isNull);
    });

    test('a stop that was not rescheduled carries no link', () async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      await insertStop(
        stopId: 'stop-1',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        sequence: 1,
        scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
      );

      final stop = (await sut.watchDayStops().first).single;

      expect(stop.rescheduledFromStopId, isNull);
      expect(stop.rescheduledFromAt, isNull);
    });
  });

  group('rescheduleStopToDay', () {
    late DateTime now;

    setUp(() async {
      await insertRoute('route-today', todayStr);
      now = DateTime.now();
      await insertStop(
        stopId: 'stop-1',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
      );
    });

    test('marks the stop rescheduled, stores the day and time it goes to '
        'and queues it, without adding a stop to today\'s route', () async {
      final day = DateTime(now.year, now.month, now.day + 2);

      final id = await sut.rescheduleStopToDay(
        'stop-1',
        DayReschedule(day, hour: 10, minute: 15),
      );

      final row = await (db.select(
        db.scheduledVisitTable,
      )..where((t) => t.scheduledVisitId.equals(id))).getSingle();
      expect(row.rescheduledFromStopId, 'stop-1');
      expect(row.date, day);
      expect(row.scheduledTime, '10:15:00');
      final queued = await (db.select(
        db.pendingChangeTable,
      )..where((t) => t.entity.equals('scheduled_visit'))).get();
      expect(queued.map((c) => (c.entityId, c.action)), [(id, 'insert')]);

      final stops = await sut.watchDayStops().first;
      expect(stops.map((s) => s.id), ['stop-1']);
      final origin = stops.single;
      expect(origin.status, StopStatus.rescheduled);
      expect(origin.rescheduledToAt, isNull);
      expect(origin.rescheduledToDay?.day, day);
      expect(origin.rescheduledToDay?.hour, 10);
      expect(origin.rescheduledToDay?.minute, 15);
    });

    test('keeps showing rescheduled after the server reports the stop '
        'finished, until the visit for the other day is rejected', () async {
      final id = await sut.rescheduleStopToDay(
        'stop-1',
        DayReschedule(DateTime(now.year, now.month, now.day + 1)),
      );
      // The pull: the server does not mark a reschedule to another day.
      await (db.update(db.routeStopTable)
            ..where((t) => t.routeStopId.equals('stop-1')))
          .write(const RouteStopTableCompanion(status: drift.Value('done')));

      var origin = (await sut.watchDayStops().first).single;
      expect(origin.status, StopStatus.rescheduled);
      expect(origin.rescheduledToDay, isNotNull);

      await (db.update(
        db.scheduledVisitTable,
      )..where((t) => t.scheduledVisitId.equals(id))).write(
        const ScheduledVisitTableCompanion(enabled: drift.Value(false)),
      );

      origin = (await sut.watchDayStops().first).single;
      expect(origin.status, StopStatus.done);
      expect(origin.rescheduledToDay, isNull);
    });

    test('keeps the day without a time when none was chosen', () async {
      final day = DateTime(now.year, now.month, now.day + 1, 18, 40);

      final id = await sut.rescheduleStopToDay('stop-1', DayReschedule(day));

      final row = await (db.select(
        db.scheduledVisitTable,
      )..where((t) => t.scheduledVisitId.equals(id))).getSingle();
      expect(row.date, DateTime(day.year, day.month, day.day));
      expect(row.scheduledTime, isNull);
      final origin = (await sut.watchDayStops().first).single;
      expect(origin.rescheduledToDay?.hasTime, isFalse);
    });

    test('a stop that came from another day carries that day', () async {
      final monday = DateTime(now.year, now.month, now.day - 2);
      await (db.update(
        db.routeStopTable,
      )..where((t) => t.routeStopId.equals('stop-1'))).write(
        RouteStopTableCompanion(rescheduledFromDate: drift.Value(monday)),
      );

      final stop = (await sut.watchDayStops().first).single;

      expect(stop.rescheduledFromDate, monday);
      expect(stop.rescheduledFromStopId, isNull);
      expect(stop.rescheduledToDay, isNull);
    });
  });

  group('watchDayStops — requested visit', () {
    Future<void> markRequested(
      String stopId, {
      String? note,
      bool enabled = true,
    }) =>
        (db.update(
          db.routeStopTable,
        )..where((t) => t.routeStopId.equals(stopId))).write(
          RouteStopTableCompanion(
            isRequested: const drift.Value(true),
            note: drift.Value(note),
            enabled: drift.Value(enabled),
          ),
        );

    Future<void> seedTodayStop(String stopId, {int hour = 9}) async {
      final now = DateTime.now();
      await insertStop(
        stopId: stopId,
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        scheduledAt: DateTime(now.year, now.month, now.day, hour),
      );
    }

    setUp(() => insertRoute('route-today', todayStr));

    test('exposes the mark and the note of a requested stop', () async {
      await seedTodayStop('stop-1');
      await seedTodayStop('stop-2', hour: 10);
      await markRequested('stop-1', note: 'Llamar antes');

      final stops = await sut.watchDayStops().first;

      final requested = stops.singleWhere((s) => s.id == 'stop-1');
      expect(requested.isRequested, isTrue);
      expect(requested.note, 'Llamar antes');
      final normal = stops.singleWhere((s) => s.id == 'stop-2');
      expect(normal.isRequested, isFalse);
      expect(normal.note, isNull);
    });

    test('hides a disabled requested stop', () async {
      await seedTodayStop('stop-1');
      await markRequested('stop-1', note: 'Llamar antes', enabled: false);

      expect(await sut.watchDayStops().first, isEmpty);
    });

    test(
      'a stop rescheduled from a requested stop shows the same mark',
      () async {
        await seedTodayStop('stop-1');
        await markRequested('stop-1', note: 'Llamar antes');
        final now = DateTime.now();

        final newId = await sut.rescheduleStop(
          'stop-1',
          DateTime(now.year, now.month, now.day, 16, 30),
        );

        final created = (await sut.watchDayStops().first).singleWhere(
          (s) => s.id == newId,
        );
        expect(created.isRequested, isTrue);
        expect(created.note, 'Llamar antes');
        // The mark is read from the original, not copied onto the new row.
        final row = await (db.select(
          db.routeStopTable,
        )..where((t) => t.routeStopId.equals(newId))).getSingle();
        expect(row.isRequested, isFalse);
        expect(row.note, isNull);

        // Rescheduling again still reaches the requested original.
        final againId = await sut.rescheduleStop(
          newId,
          DateTime(now.year, now.month, now.day, 18),
        );
        final again = (await sut.watchDayStops().first).singleWhere(
          (s) => s.id == againId,
        );
        expect(again.isRequested, isTrue);
        expect(again.note, 'Llamar antes');
      },
    );

    test('a stop rescheduled from a covered stop keeps the cover and the '
        'owner driver', () async {
      await seedTodayStop('stop-1');
      await (db.update(
        db.routeStopTable,
      )..where((t) => t.routeStopId.equals('stop-1'))).write(
        const RouteStopTableCompanion(
          isCover: drift.Value(true),
          coveredDriverName: drift.Value('Pedro'),
        ),
      );
      final now = DateTime.now();

      final newId = await sut.rescheduleStop(
        'stop-1',
        DateTime(now.year, now.month, now.day, 16, 30),
      );
      final created = (await sut.watchDayStops().first).singleWhere(
        (s) => s.id == newId,
      );
      expect(created.isCover, isTrue);
      expect(created.coveredDriverName, 'Pedro');

      final againId = await sut.rescheduleStop(
        newId,
        DateTime(now.year, now.month, now.day, 18),
      );
      final again = (await sut.watchDayStops().first).singleWhere(
        (s) => s.id == againId,
      );
      expect(again.isCover, isTrue);
      expect(again.coveredDriverName, 'Pedro');
    });

    test('a stop rescheduled from an own stop is not covered', () async {
      await seedTodayStop('stop-1');
      final now = DateTime.now();

      final newId = await sut.rescheduleStop(
        'stop-1',
        DateTime(now.year, now.month, now.day, 16, 30),
      );
      final created = (await sut.watchDayStops().first).singleWhere(
        (s) => s.id == newId,
      );
      expect(created.isCover, isFalse);
      expect(created.coveredDriverName, isNull);
    });

    test('a stop rescheduled from a normal stop is not requested', () async {
      await seedTodayStop('stop-1');
      final now = DateTime.now();

      final newId = await sut.rescheduleStop(
        'stop-1',
        DateTime(now.year, now.month, now.day, 16, 30),
      );

      final created = (await sut.watchDayStops().first).singleWhere(
        (s) => s.id == newId,
      );
      expect(created.isRequested, isFalse);
      expect(created.note, isNull);
    });
  });

  group('watchDayStops — visit summary', () {
    Future<void> closedStop(String stopId, {int? outcomeId}) async {
      final now = DateTime.now();
      await insertStop(
        stopId: stopId,
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        status: 'done',
        scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
      );
      await db
          .into(db.visitTable)
          .insert(
            VisitTableCompanion.insert(
              routeStopId: stopId,
              customerId: 'mock-customer-1',
              visitType: outcomeId == null ? 'sale' : 'visit',
              outcomeId: drift.Value(outcomeId),
              arrived_at: now,
            ),
          );
    }

    Future<void> sale(String id, String stopId, int total, String method) => db
        .into(db.saleTable)
        .insert(
          SaleTableCompanion.insert(
            saleId: drift.Value(id),
            customerId: 'mock-customer-1',
            totalAmount: total,
            paymentMethod: method,
            quantity: 0,
            shipping_amount: 0,
            visitId: drift.Value(stopId),
          ),
        );

    Future<void> payment(String stopId, int amount, {String? saleId}) => db
        .into(db.paymentTable)
        .insert(
          PaymentTableCompanion.insert(
            customerId: 'mock-customer-1',
            amount: amount,
            paymentMethod: 'EFECTIVO',
            visitId: drift.Value(stopId),
            saleId: drift.Value(saleId),
          ),
        );

    Future<void> containerReturn(String stopId, String type, int qty) => db
        .into(db.containerMovementTable)
        .insert(
          ContainerMovementTableCompanion.insert(
            customerId: 'mock-customer-1',
            containerType: type,
            deliveredQuantity: 1,
            returnedQuantity: qty,
            visitId: drift.Value(stopId),
          ),
        );

    setUp(() async {
      await insertRoute('route-today', todayStr);
      await db
          .into(db.visitOutcomeTable)
          .insert(
            VisitOutcomeTableCompanion.insert(
              id: drift.Value(2),
              code: const drift.Value('refused'),
              name: 'No quiso',
            ),
          );
    });

    test('a sale visit sums its sales and their methods, without the '
        'payments that settle them', () async {
      await closedStop('stop-1');
      await sale('sale-1', 'stop-1', 5000, 'cash');
      await sale('sale-2', 'stop-1', 700, 'cash');
      await payment('stop-1', 5000, saleId: 'sale-1');

      final visit = (await sut.watchDayStops().first).single.visit!;

      expect(visit.outcome, isNull);
      expect(visit.salesTotal, 5700);
      expect(visit.saleMethods, [PaymentMethod.cash]);
      expect(visit.collected, 0);
      expect(visit.returned, 0);
    });

    test('a visit without sale carries its outcome, the payments and the '
        'containers returned', () async {
      await closedStop('stop-1', outcomeId: 2);
      await payment('stop-1', 2000);
      await containerReturn('stop-1', 'BIDON_20L', 2);
      await containerReturn('stop-1', 'SIFON_2L', 1);

      final visit = (await sut.watchDayStops().first).single.visit!;

      expect(visit.outcome?.name, 'No quiso');
      expect(visit.outcome?.code, 'refused');
      expect(visit.visitId, isNotNull);
      expect(visit.arrivedAt, isNotNull);
      expect(visit.hasSales, isFalse);
      expect(visit.collected, 2000);
      expect(visit.returned, 3);
    });

    test('cancelled sales and payments no longer count in the '
        'summary', () async {
      await closedStop('stop-1');
      await sale('sale-1', 'stop-1', 5000, 'cash');
      await sale('sale-2', 'stop-1', 700, 'credit');
      await payment('stop-1', 300);
      await payment('stop-1', 200);
      await db.customStatement(
        "UPDATE sales SET status = 'CANCELLED' WHERE sale_id = 'sale-2'",
      );
      await db.customStatement(
        "UPDATE payments SET status = 'CANCELLED' WHERE amount = 200",
      );

      final visit = (await sut.watchDayStops().first).single.visit!;

      expect(visit.salesTotal, 5000);
      expect(visit.saleMethods, [PaymentMethod.cash]);
      expect(visit.collected, 300);
    });

    Future<void> rentalDelivery(
      String id,
      String stopId, {
      bool cancelled = false,
    }) => db
        .into(db.rentalDeliveryTable)
        .insert(
          RentalDeliveryTableCompanion.insert(
            rentalDeliveryId: drift.Value(id),
            customerId: 'mock-customer-1',
            visitId: drift.Value(stopId),
            cancelledAt: drift.Value(cancelled ? DateTime.now() : null),
          ),
        );

    test('a visit with only rental deliveries counts them as deliveries, '
        'without sales', () async {
      await closedStop('stop-1');
      await rentalDelivery('rd-1', 'stop-1');
      await rentalDelivery('rd-2', 'stop-1');

      final visit = (await sut.watchDayStops().first).single.visit!;

      expect(visit.rentalDeliveries, 2);
      expect(visit.hasSales, isFalse);
      expect(visit.hasDeliveries, isTrue);
      expect(visit.salesTotal, 0);
    });

    test('cancelled rental deliveries and those of another visit do not '
        'count', () async {
      await closedStop('stop-1', outcomeId: 2);
      await closedStop('stop-2');
      await rentalDelivery('rd-1', 'stop-1', cancelled: true);
      await rentalDelivery('rd-2', 'stop-2');

      final stops = await sut.watchDayStops().first;
      final visit = stops.singleWhere((s) => s.id == 'stop-1').visit!;

      expect(visit.rentalDeliveries, 0);
      expect(visit.hasDeliveries, isFalse);
      expect(
        stops.singleWhere((s) => s.id == 'stop-2').visit!.rentalDeliveries,
        1,
      );
    });

    test('a stop without a visit has no summary', () async {
      final now = DateTime.now();
      await insertStop(
        stopId: 'stop-1',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        scheduledAt: DateTime(now.year, now.month, now.day, 9, 0),
      );

      expect((await sut.watchDayStops().first).single.visit, isNull);
    });

    test('re-emits when a record of the visit is written', () async {
      await closedStop('stop-1', outcomeId: 2);
      final emissions = <List<RouteStop>>[];
      final sub = sut.watchDayStops().listen(emissions.add);
      addTearDown(sub.cancel);
      await Future.delayed(const Duration(milliseconds: 30));

      await payment('stop-1', 2000);
      await Future.delayed(const Duration(milliseconds: 30));

      expect(emissions.last.single.visit?.collected, 2000);
    });

    test('re-emits when a rental delivery of the visit is written', () async {
      await closedStop('stop-1');
      final emissions = <List<RouteStop>>[];
      final sub = sut.watchDayStops().listen(emissions.add);
      addTearDown(sub.cancel);
      await Future.delayed(const Duration(milliseconds: 30));

      await rentalDelivery('rd-1', 'stop-1');
      await Future.delayed(const Duration(milliseconds: 30));

      expect(emissions.last.single.visit?.rentalDeliveries, 1);
    });
  });

  // ──────────────────────────────────────────────────────────────────────────
  // A disabled customer keeps its closed stops of the day
  // ──────────────────────────────────────────────────────────────────────────

  group('watchDayStops — disabled customer', () {
    final now = DateTime.now();
    DateTime at(int hour) => DateTime(now.year, now.month, now.day, hour);

    Future<void> disableCustomer(String customerId) =>
        (db.update(db.customerTable)
              ..where((t) => t.customerId.equals(customerId)))
            .write(const CustomerTableCompanion(enabled: drift.Value(false)));

    Future<void> visit(String stopId, String customerId) => db
        .into(db.visitTable)
        .insert(
          VisitTableCompanion.insert(
            routeStopId: stopId,
            customerId: customerId,
            visitType: 'sale',
            arrived_at: now,
          ),
        );

    setUp(() async {
      await insertRoute('route-today', todayStr);
      // mock-customer-1: a stop closed with a cash sale; a pending one later.
      await insertStop(
        stopId: 'stop-closed',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        sequence: 1,
        status: 'done',
        scheduledAt: at(9),
      );
      await visit('stop-closed', 'mock-customer-1');
      await db
          .into(db.saleTable)
          .insert(
            SaleTableCompanion.insert(
              saleId: const drift.Value('sale-1'),
              customerId: 'mock-customer-1',
              totalAmount: 5700,
              paymentMethod: 'cash',
              quantity: 0,
              shipping_amount: 0,
              visitId: const drift.Value('stop-closed'),
            ),
          );
      await insertStop(
        stopId: 'stop-pending',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        sequence: 2,
        scheduledAt: at(15),
      );
      // mock-customer-2 stays enabled with one pending stop.
      await insertStop(
        stopId: 'stop-other',
        routeId: 'route-today',
        customerId: 'mock-customer-2',
        sequence: 3,
        scheduledAt: at(11),
      );
    });

    test('its closed stop stays with its visit summary', () async {
      await disableCustomer('mock-customer-1');

      final stops = await sut.watchDayStops().first;
      final closed = stops.where((s) => s.id == 'stop-closed').single;

      expect(closed.status, StopStatus.done);
      expect(closed.customer.name, 'José García');
      expect(closed.visit?.salesTotal, 5700);
      expect(closed.visit?.saleMethods, [PaymentMethod.cash]);
    });

    test('its absent and rescheduled stops stay too', () async {
      await insertStop(
        stopId: 'stop-absent',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        sequence: 4,
        status: 'absent',
        scheduledAt: at(10),
      );
      await insertStop(
        stopId: 'stop-rescheduled',
        routeId: 'route-today',
        customerId: 'mock-customer-1',
        sequence: 5,
        status: 'rescheduled',
        scheduledAt: at(12),
      );
      await disableCustomer('mock-customer-1');

      final ids = (await sut.watchDayStops().first).map((s) => s.id);

      expect(ids, containsAll(['stop-absent', 'stop-rescheduled']));
    });

    test('a pending stop with a recorded visit stays', () async {
      await visit('stop-pending', 'mock-customer-1');
      await disableCustomer('mock-customer-1');

      final ids = (await sut.watchDayStops().first).map((s) => s.id);

      expect(ids, contains('stop-pending'));
    });

    test('its pending stop without a visit is hidden', () async {
      await disableCustomer('mock-customer-1');

      final ids = (await sut.watchDayStops().first).map((s) => s.id);

      expect(ids, isNot(contains('stop-pending')));
      expect(ids, containsAll(['stop-closed', 'stop-other']));
    });

    test('the day counters count the closed stop and not the pending '
        'one', () async {
      await disableCustomer('mock-customer-1');

      final stops = await sut.watchDayStops().first;
      final pending = stops.where((s) => s.status == StopStatus.pending);

      expect(stops.length, 2);
      expect(stops.length - pending.length, 1);
      expect(pending.map((s) => s.id), ['stop-other']);
    });

    test('disabling the customer while watching drops only the pending '
        'stop', () async {
      final emissions = <List<RouteStop>>[];
      final sub = sut.watchDayStops().listen(emissions.add);
      addTearDown(sub.cancel);
      await Future.delayed(const Duration(milliseconds: 30));
      expect(emissions.last.length, 3);

      await disableCustomer('mock-customer-1');
      await Future.delayed(const Duration(milliseconds: 30));

      expect(emissions.last.map((s) => s.id), ['stop-other', 'stop-closed']);
    });
  });

  // ──────────────────────────────────────────────────────────────────────────
  // S7 — the customer's time window for the route date's weekday
  // ──────────────────────────────────────────────────────────────────────────

  group('watchDayStops — customer time window (S7)', () {
    // Wednesday: the seeded mock-customer-3 prefers Wednesday 09:00–13:00,
    // mock-customer-1 only Monday.
    final wednesday = DateTime(2026, 10, 28, 7);
    late RouteRepository repo;

    setUp(() async {
      repo = DriftRouteRepository(db, now: () => wednesday);
      await insertRoute('route-wed', '2026-10-28');
    });

    Future<void> insertPreference(
      String id,
      String customerId, {
      required int day,
      required String start,
      String? end,
      bool enabled = true,
    }) => db
        .into(db.customerPreferenceTable)
        .insert(
          CustomerPreferenceTableCompanion.insert(
            customerPreferenceId: drift.Value(id),
            customerId: drift.Value(customerId),
            dayOfWeek: drift.Value(day),
            timeWindowStart: start,
            timeWindowEnd: drift.Value(end),
            enabled: drift.Value(enabled),
          ),
        );

    Future<RouteStop> stopOf(String customerId) async {
      final stops = await repo.watchDayStops().first;
      return stops.singleWhere((s) => s.customer.id == customerId);
    }

    test('carries the window of the route weekday', () async {
      await insertStop(
        stopId: 'stop-3',
        routeId: 'route-wed',
        customerId: 'mock-customer-3',
        scheduledAt: DateTime(2026, 10, 28, 8, 15),
        scheduledTime: '08:15:00',
      );

      final stop = await stopOf('mock-customer-3');

      expect(stop.timeWindow?.start, '09:00');
      expect(stop.timeWindow?.end, '13:00');
      expect(stop.timeLabel, '09:00 – 13:00');
    });

    test('without a window that weekday it keeps the scheduled time', () async {
      await insertStop(
        stopId: 'stop-1',
        routeId: 'route-wed',
        customerId: 'mock-customer-1',
        scheduledAt: DateTime(2026, 10, 28, 8, 15),
        scheduledTime: '08:15:00',
      );

      final stop = await stopOf('mock-customer-1');

      expect(stop.timeWindow, isNull);
      expect(stop.timeLabel, '08:15');
    });

    test(
      'a disabled window or one without an end or a start is not shown',
      () async {
        await insertPreference(
          'p-off',
          'mock-customer-1',
          day: 3,
          start: '08:00',
          end: '10:00',
          enabled: false,
        );
        await insertPreference(
          'p-open',
          'mock-customer-2',
          day: 3,
          start: '10:00',
        );
        await insertPreference(
          'p-until',
          'mock-customer-4',
          day: 3,
          start: '00:00',
          end: '11:00',
        );
        for (final (i, customer) in [
          'mock-customer-1',
          'mock-customer-2',
          'mock-customer-4',
        ].indexed) {
          await insertStop(
            stopId: 'stop-$i',
            routeId: 'route-wed',
            customerId: customer,
            sequence: i,
            scheduledAt: DateTime(2026, 10, 28, 9),
            scheduledTime: '09:00:00',
          );
        }

        final stops = await repo.watchDayStops().first;

        expect(stops.map((s) => s.timeWindow), everyElement(isNull));
        expect(stops.map((s) => s.timeLabel), everyElement('09:00'));
      },
    );

    test('with two windows that day the earliest is shown, as HH:mm', () async {
      await insertPreference(
        'p-late',
        'mock-customer-1',
        day: 3,
        start: '16:00:00',
        end: '18:00:00',
      );
      await insertPreference(
        'p-early',
        'mock-customer-1',
        day: 3,
        start: '8:15:00',
        end: '10:30:00',
      );
      await insertStop(
        stopId: 'stop-1',
        routeId: 'route-wed',
        customerId: 'mock-customer-1',
        scheduledAt: DateTime(2026, 10, 28, 9),
      );

      expect((await stopOf('mock-customer-1')).timeLabel, '08:15 – 10:30');
    });

    test('a stop without a scheduled time shows the window', () async {
      await insertStop(
        stopId: 'stop-3',
        routeId: 'route-wed',
        customerId: 'mock-customer-3',
        scheduledAt: DateTime(2026, 10, 28),
      );

      final stop = await stopOf('mock-customer-3');

      expect(stop.hasScheduledTime, isFalse);
      expect(stop.timeLabel, '09:00 – 13:00');
    });

    test(
      'the order still follows the scheduled time, not the window',
      () async {
        await insertPreference(
          'p-1',
          'mock-customer-1',
          day: 3,
          start: '07:00',
          end: '08:00',
        );
        await insertStop(
          stopId: 'stop-early-window-late-time',
          routeId: 'route-wed',
          customerId: 'mock-customer-1',
          scheduledAt: DateTime(2026, 10, 28, 11),
          scheduledTime: '11:00:00',
        );
        await insertStop(
          stopId: 'stop-late-window-early-time',
          routeId: 'route-wed',
          customerId: 'mock-customer-3',
          sequence: 2,
          scheduledAt: DateTime(2026, 10, 28, 8),
          scheduledTime: '08:00:00',
        );

        final stops = await repo.watchDayStops().first;

        expect(stops.map((s) => s.id), [
          'stop-late-window-early-time',
          'stop-early-window-late-time',
        ]);
      },
    );

    test('re-emits when the customer changes the window', () async {
      await insertStop(
        stopId: 'stop-1',
        routeId: 'route-wed',
        customerId: 'mock-customer-1',
        scheduledAt: DateTime(2026, 10, 28, 9),
        scheduledTime: '09:00:00',
      );
      final emissions = <List<RouteStop>>[];
      final sub = repo.watchDayStops().listen(emissions.add);
      addTearDown(sub.cancel);
      await Future.delayed(const Duration(milliseconds: 30));
      expect(emissions.last.single.timeLabel, '09:00');

      await insertPreference(
        'p-new',
        'mock-customer-1',
        day: 3,
        start: '08:15',
        end: '10:30',
      );
      await Future.delayed(const Duration(milliseconds: 30));

      expect(emissions.last.single.timeLabel, '08:15 – 10:30');
    });
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Route number and visited order (field test 4: S3, S4, S5)
  // ──────────────────────────────────────────────────────────────────────────

  group('route number (S3–S5)', () {
    const customers = [
      'mock-customer-1',
      'mock-customer-2',
      'mock-customer-3',
      'mock-customer-4',
    ];

    /// Today's route with [count] pending stops `stop-1`..`stop-N` at
    /// positions 1..N.
    Future<void> seedRoute(int count) async {
      await insertRoute('route-today', todayStr);
      final now = DateTime.now();
      for (var i = 1; i <= count; i++) {
        await insertStop(
          stopId: 'stop-$i',
          routeId: 'route-today',
          customerId: customers[(i - 1) % customers.length],
          sequence: i,
          position: i,
          scheduledAt: DateTime(now.year, now.month, now.day, 8, 0),
        );
      }
    }

    /// Closes [stopId] as done at [at], as the visit close does.
    Future<void> closeAt(String stopId, DateTime at) =>
        (db.update(
          db.routeStopTable,
        )..where((t) => t.routeStopId.equals(stopId))).write(
          RouteStopTableCompanion(
            status: const drift.Value('done'),
            visitedAt: drift.Value(at),
          ),
        );

    DateTime todayAt(int hour, int minute) {
      final now = DateTime.now();
      return DateTime(now.year, now.month, now.day, hour, minute);
    }

    Future<List<(String, int?)>> listed() async => [
      for (final s in await sut.watchDayStops().first) (s.id, s.routeNumber),
    ];

    Future<Map<String, int?>> positions() async => {
      for (final r in await db.select(db.routeStopTable).get())
        r.routeStopId: r.position,
    };

    Future<Map<String, dynamic>> queuedOrder() async {
      final queued = await db.select(db.pendingChangeTable).get();
      expect(queued, hasLength(1));
      expect(queued.single.entity, 'route_stop_order');
      return jsonDecode(queued.single.payload!) as Map<String, dynamic>;
    }

    test(
      'each stop carries its route number, kept after visits out of '
      'sequence; visited go last in route order, not visit order (L14)',
      () async {
        await seedRoute(5);
        expect(await listed(), [
          ('stop-1', 1),
          ('stop-2', 2),
          ('stop-3', 3),
          ('stop-4', 4),
          ('stop-5', 5),
        ]);

        await closeAt('stop-1', todayAt(9, 0));
        await closeAt('stop-3', todayAt(9, 10));
        expect(await listed(), [
          ('stop-2', 2),
          ('stop-4', 4),
          ('stop-5', 5),
          ('stop-1', 1),
          ('stop-3', 3),
        ]);

        await closeAt('stop-2', todayAt(9, 20));
        expect(await listed(), [
          ('stop-4', 4),
          ('stop-5', 5),
          ('stop-1', 1),
          ('stop-2', 2),
          ('stop-3', 3),
        ]);
      },
    );

    test('visited out of sequence 1, 3, 2, 5, 4 are listed 1, 2, 3, 4, 5 '
        '(L14)', () async {
      await seedRoute(6);
      for (final (stopId, minute) in [
        ('stop-1', 0),
        ('stop-3', 10),
        ('stop-2', 20),
        ('stop-5', 30),
        ('stop-4', 40),
      ]) {
        await closeAt(stopId, todayAt(9, minute));
      }

      expect(await listed(), [
        ('stop-6', 6),
        ('stop-1', 1),
        ('stop-2', 2),
        ('stop-3', 3),
        ('stop-4', 4),
        ('stop-5', 5),
      ]);
    });

    test('a closed stop without a close time is ordered by its route '
        'number, not its visit arrival', () async {
      await seedRoute(3);
      for (final (stopId, customer, minute) in [
        ('stop-1', 'mock-customer-1', 30),
        ('stop-2', 'mock-customer-2', 5),
      ]) {
        await (db.update(db.routeStopTable)
              ..where((t) => t.routeStopId.equals(stopId)))
            .write(const RouteStopTableCompanion(status: drift.Value('done')));
        await db
            .into(db.visitTable)
            .insert(
              VisitTableCompanion.insert(
                routeStopId: stopId,
                customerId: customer,
                visitType: 'sale',
                arrived_at: todayAt(9, minute),
              ),
            );
      }

      expect(await listed(), [('stop-3', 3), ('stop-1', 1), ('stop-2', 2)]);
    });

    test('a reorder after 10 visits numbers the pending from 11 and keeps '
        'the visited numbers', () async {
      await seedRoute(13);
      for (var i = 1; i <= 10; i++) {
        await closeAt('stop-$i', todayAt(8, i));
      }

      await sut.reorderDayStops([
        'stop-13',
        'stop-11',
        'stop-12',
        for (var i = 1; i <= 10; i++) 'stop-$i',
      ]);

      expect(await positions(), {
        for (var i = 1; i <= 10; i++) 'stop-$i': i,
        'stop-13': 11,
        'stop-11': 12,
        'stop-12': 13,
      });
      expect((await listed()).take(3), [
        ('stop-13', 11),
        ('stop-11', 12),
        ('stop-12', 13),
      ]);
      expect((await queuedOrder())['stops'], [
        for (var i = 1; i <= 10; i++) 'stop-$i',
        'stop-13',
        'stop-11',
        'stop-12',
      ]);
    });

    test(
      'a reorder with 1 and 3 visited gives the pending 2, 4 and 5',
      () async {
        await seedRoute(5);
        await closeAt('stop-1', todayAt(9, 0));
        await closeAt('stop-3', todayAt(9, 10));

        await sut.reorderDayStops(['stop-5', 'stop-4', 'stop-2']);

        expect(await positions(), {
          'stop-1': 1,
          'stop-5': 2,
          'stop-3': 3,
          'stop-4': 4,
          'stop-2': 5,
        });
        expect(await listed(), [
          ('stop-5', 2),
          ('stop-4', 4),
          ('stop-2', 5),
          ('stop-1', 1),
          ('stop-3', 3),
        ]);
        expect((await queuedOrder())['stops'], [
          'stop-1',
          'stop-5',
          'stop-3',
          'stop-4',
          'stop-2',
        ]);
      },
    );

    group('same-day reschedule keeps the place (S2)', () {
      DateTime todayAtHour(int hour, int minute) => todayAt(hour, minute);

      test('the replacement takes the number and place of the original, '
          'which is not listed', () async {
        await seedRoute(5);

        final newId = await sut.rescheduleStop('stop-3', todayAtHour(16, 30));

        final stops = await sut.watchDayStops().first;
        // The pending replacement lists with the visited ones (L13).
        expect(stops.map((s) => (s.id, s.routeNumber)), [
          ('stop-1', 1),
          ('stop-2', 2),
          ('stop-4', 4),
          ('stop-5', 5),
          (newId, 3),
        ]);
        final replacement = stops.singleWhere((s) => s.id == newId);
        expect(replacement.status, StopStatus.pending);
        expect(replacement.scheduledAt, todayAtHour(16, 30));
        expect(replacement.rescheduledFromStopId, 'stop-3');
        // The seeded stops have no time, so none is named (S4).
        expect(replacement.rescheduledFromAt, isNull);
      });

      test('with visited stops the pending replacement keeps the number of '
          'the original and lists with the visited ones in route order '
          '(L10, L13)', () async {
        await seedRoute(5);
        await closeAt('stop-1', todayAtHour(9, 0));

        final newId = await sut.rescheduleStop('stop-2', todayAtHour(16, 30));

        expect(await listed(), [
          ('stop-3', 3),
          ('stop-4', 4),
          ('stop-5', 5),
          ('stop-1', 1),
          (newId, 2),
        ]);
      });

      test(
        'a replacement without a time keeps the original place and lists '
        'after the pending stops, not first by its placeholder (S4)',
        () async {
          await seedRoute(4);

          final newId = await sut.rescheduleStop('stop-2', null);

          expect(await listed(), [
            ('stop-1', 1),
            ('stop-3', 3),
            ('stop-4', 4),
            (newId, 2),
          ]);
        },
      );

      test('once attended the replacement stays in the original place among '
          'the closed stops', () async {
        await seedRoute(3);

        final newId = await sut.rescheduleStop('stop-2', todayAtHour(16, 30));
        await closeAt(newId, todayAtHour(17, 0));
        await closeAt('stop-1', todayAtHour(17, 10));

        expect(await listed(), [('stop-3', 3), ('stop-1', 1), (newId, 2)]);
      });

      test('a chain of two reschedules shows only the last stop, in the '
          'place of the first one', () async {
        await seedRoute(4);

        final firstId = await sut.rescheduleStop('stop-2', todayAtHour(12, 0));
        final secondId = await sut.rescheduleStop(firstId, todayAtHour(16, 0));

        final stops = await sut.watchDayStops().first;
        expect(stops.map((s) => (s.id, s.routeNumber)), [
          ('stop-1', 1),
          ('stop-3', 3),
          ('stop-4', 4),
          (secondId, 2),
        ]);
        final last = stops.singleWhere((s) => s.id == secondId);
        expect(last.rescheduledFromStopId, firstId);
        expect(last.rescheduledFromAt, todayAtHour(12, 0));
        expect(last.scheduledAt, todayAtHour(16, 0));
      });

      test('a stop rescheduled to another day keeps showing as today, '
          'rescheduled, with its number', () async {
        await seedRoute(3);

        await sut.rescheduleStopToDay(
          'stop-2',
          DayReschedule(DateTime.now().add(const Duration(days: 2))),
        );

        final stops = await sut.watchDayStops().first;
        expect(stops.map((s) => (s.id, s.routeNumber)), [
          ('stop-1', 1),
          ('stop-3', 3),
          ('stop-2', 2),
        ]);
        expect(
          stops.singleWhere((s) => s.id == 'stop-2').status,
          StopStatus.rescheduled,
        );
      });

      test(
        'the reschedule writes no position and queues no route order',
        () async {
          await seedRoute(3);

          await sut.rescheduleStop('stop-2', todayAtHour(16, 30));

          final rows = await db.select(db.routeStopTable).get();
          expect(
            rows
                .where((r) => r.rescheduledFromStopId == 'stop-2')
                .single
                .position,
            isNull,
          );
          expect(await positions(), containsPair('stop-2', 2));
          final queued = await db.select(db.pendingChangeTable).get();
          expect(
            queued.map((c) => c.entity),
            isNot(contains('route_stop_order')),
          );
        },
      );

      test('after the pull brings the places the server gives (original k, '
          'copy k+1, the following shifted +1) the copy keeps the place and '
          'number of the original and the following keep theirs', () async {
        await seedRoute(5);
        await (db.update(db.routeTable)
              ..where((t) => t.routeId.equals('route-today')))
            .write(const RouteTableCompanion(serverId: drift.Value(7)));
        for (var i = 0; i < customers.length; i++) {
          await (db.update(db.customerTable)
                ..where((t) => t.customerId.equals(customers[i])))
              .write(CustomerTableCompanion(serverId: drift.Value(11 + i)));
        }
        for (var i = 1; i <= 5; i++) {
          await (db.update(db.routeStopTable)
                ..where((t) => t.routeStopId.equals('stop-$i')))
              .write(RouteStopTableCompanion(serverId: drift.Value(70 + i)));
        }
        final newId = await sut.rescheduleStop('stop-3', todayAtHour(16, 30));
        final shown = [
          ('stop-1', 1),
          ('stop-2', 2),
          ('stop-4', 4),
          ('stop-5', 5),
          (newId, 3),
        ];
        expect(await listed(), shown);
        // The reschedule reached the server, which answered with its id.
        await db
            .update(db.pendingChangeTable)
            .write(
              const PendingChangeTableCompanion(status: drift.Value('sent')),
            );
        await (db.update(db.routeStopTable)
              ..where((t) => t.routeStopId.equals(newId)))
            .write(const RouteStopTableCompanion(serverId: drift.Value(80)));

        Map<String, dynamic> row(
          int id,
          int customer,
          int position, {
          String status = 'PENDING',
          String? clientUuid,
          int? rescheduledFrom,
          String? time,
        }) => {
          'id': id,
          'client_uuid': clientUuid,
          'route_id': 7,
          'customer_id': customer,
          'address_id': null,
          'scheduled_time': time,
          'is_rescheduled_from': rescheduledFrom,
          'status': status,
          'position': position,
        };
        await StopApplier(db).applyChanges(
          {
            'route_stops': [
              row(71, 11, 1),
              row(72, 12, 2),
              row(73, 13, 3, status: 'RESCHEDULED'),
              row(
                80,
                13,
                4,
                clientUuid: newId,
                rescheduledFrom: 73,
                time: '16:30:00',
              ),
              row(74, 14, 5),
              row(75, 11, 6),
            ],
          },
          PullContext(unsent: await Unsent.load(db), ids: ServerIds.stored(db)),
        );

        expect(await positions(), {
          'stop-1': 1,
          'stop-2': 2,
          'stop-3': 3,
          newId: 4,
          'stop-4': 5,
          'stop-5': 6,
        });
        expect(await listed(), shown);
        final copy = (await sut.watchDayStops().first).singleWhere(
          (s) => s.id == newId,
        );
        expect(copy.rescheduledFromStopId, 'stop-3');
        expect(copy.scheduledAt, todayAtHour(16, 30));
      });

      test('a reorder without moves after the reschedule sends the same '
          'customer order as before it', () async {
        await seedRoute(5);
        Future<List<String>> customerOrderOf(List<dynamic> stopIds) async {
          final rows = await db.select(db.routeStopTable).get();
          final customerOf = {
            for (final r in rows) r.routeStopId: r.customerId,
          };
          final customers = <String>[];
          for (final id in stopIds) {
            final customer = customerOf[id as String]!;
            // The original and its replacement are the same customer in a
            // row: it is one place in the order.
            if (customers.isEmpty || customers.last != customer) {
              customers.add(customer);
            }
          }
          return customers;
        }

        // The unmoved input the reorder screen saves: the stops in route
        // number order, the pending ones first, then the closed ones.
        Future<List<String>> unmovedOrder() async {
          final byNumber = [...await sut.watchDayStops().first]
            ..sort((a, b) => a.routeNumber!.compareTo(b.routeNumber!));
          return [
            for (final s in byNumber)
              if (s.status == StopStatus.pending) s.id,
            for (final s in byNumber)
              if (s.status != StopStatus.pending) s.id,
          ];
        }

        await sut.reorderDayStops(await unmovedOrder(), applyToTemplate: true);
        final before = await customerOrderOf(
          (await queuedOrder())['stops'] as List<dynamic>,
        );
        await db.delete(db.pendingChangeTable).go();

        final newId = await sut.rescheduleStop('stop-3', todayAtHour(16, 30));
        await db.delete(db.pendingChangeTable).go();
        await sut.reorderDayStops(await unmovedOrder(), applyToTemplate: true);

        final payload = await queuedOrder();
        expect(payload['stops'], [
          'stop-1',
          'stop-2',
          'stop-3',
          newId,
          'stop-4',
          'stop-5',
        ]);
        expect(await customerOrderOf(payload['stops'] as List), before);
        expect(await listed(), [
          ('stop-1', 1),
          ('stop-2', 2),
          ('stop-4', 4),
          ('stop-5', 5),
          (newId, 3),
        ]);
      });

      test(
        'a replacement the driver moves keeps the place it was moved to',
        () async {
          await seedRoute(5);
          final newId = await sut.rescheduleStop('stop-3', todayAtHour(16, 30));
          await db.delete(db.pendingChangeTable).go();

          await sut.reorderDayStops([
            'stop-1',
            'stop-2',
            'stop-4',
            newId,
            'stop-5',
          ]);

          expect(await listed(), [
            ('stop-1', 1),
            ('stop-2', 2),
            ('stop-4', 3),
            ('stop-5', 5),
            (newId, 4),
          ]);
          expect((await queuedOrder())['stops'], [
            'stop-1',
            'stop-2',
            'stop-3',
            'stop-4',
            newId,
            'stop-5',
          ]);
        },
      );
    });

    test('a reorder without visited stops still numbers 1..N and queues the '
        'same snapshot shape', () async {
      await seedRoute(3);

      await sut.reorderDayStops(['stop-2', 'stop-3', 'stop-1']);

      expect(await positions(), {'stop-2': 1, 'stop-3': 2, 'stop-1': 3});
      expect(await listed(), [('stop-2', 1), ('stop-3', 2), ('stop-1', 3)]);
      final payload = await queuedOrder();
      expect(payload.keys.toSet(), {'uuid', 'stops', 'applyToTemplate'});
      expect(payload['stops'], ['stop-2', 'stop-3', 'stop-1']);
      expect(payload['applyToTemplate'], isFalse);
      expect(payload['uuid'], isA<String>());
    });
  });
}

// ──────────────────────────────────────────────────────────────────────────
// Utility
// ──────────────────────────────────────────────────────────────────────────

String _dateOnly(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';
