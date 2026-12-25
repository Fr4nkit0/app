import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/pull/pull_applier.dart';
import 'package:app/features/sync/pull/stop_applier.dart';

import 'pull_support.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = memoryDatabase();
    await seedCustomer(db, id: 'cust-1', serverId: 11);
    await seedRoute(db, id: 'route-1', serverId: 7, date: '2026-10-19');
  });
  tearDown(() => db.close());

  Map<String, dynamic> stop({
    required int id,
    String? clientUuid,
    int routeId = 7,
    int customerId = 11,
    String status = 'PENDING',
    int? rescheduledFrom,
    int? position,
  }) => {
    'id': id,
    'client_uuid': clientUuid,
    'route_id': routeId,
    'customer_id': customerId,
    'address_id': null,
    'scheduled_time': '09:30:00',
    'is_rescheduled_from': rescheduledFrom,
    'status': status,
    'position': position,
  };

  Future<void> seedStop(
    String id, {
    int? serverId,
    int sequence = 1,
    int? position,
  }) => db
      .into(db.routeStopTable)
      .insert(
        RouteStopTableCompanion.insert(
          routeStopId: Value(id),
          routeId: 'route-1',
          customerId: 'cust-1',
          sequence: sequence,
          position: Value(position),
          scheduledAt: DateTime(2026, 10, 19),
          serverId: Value(serverId),
        ),
      );

  Future<RouteStopTableData> stopWithServerId(int serverId) => (db.select(
    db.routeStopTable,
  )..where((t) => t.serverId.equals(serverId))).getSingle();

  group('pull', () {
    Future<void> markStop(String id) =>
        (db.update(db.routeStopTable)..where((t) => t.routeStopId.equals(id)))
            .write(const RouteStopTableCompanion(addedByDriver: Value(true)));

    test('a stored mark is cleared when the server sends client_uuid null, '
        'and a uuid stop rescheduled from a stop not on the device is '
        'unmarked (S5)', () async {
      await seedStop('stop-a', serverId: 81);
      await markStop('stop-a');

      await StopApplier(db).applyChanges({
        'route_stops': [
          stop(id: 81),
          stop(id: 82, clientUuid: 'u-82', rescheduledFrom: 9999),
        ],
      }, await pullContext(db));

      expect((await stopWithServerId(81)).addedByDriver, isFalse);
      expect((await stopWithServerId(82)).addedByDriver, isFalse);
    });

    test(
      'a device-added stop linked by its uuid keeps its mark (S5)',
      () async {
        await seedStop('uuid-x');
        await markStop('uuid-x');

        await StopApplier(db).applyChanges({
          'route_stops': [stop(id: 80, clientUuid: 'uuid-x')],
        }, await pullContext(db));

        final linked = await stopWithServerId(80);
        expect((linked.routeStopId, linked.addedByDriver), ('uuid-x', true));
      },
    );

    test(
      'adds a new stop at the end of its route and links one created on the device',
      () async {
        await seedStop('stop-1', serverId: 71, sequence: 1);
        await seedStop('stop-uuid', sequence: 2);

        await StopApplier(db).applyChanges({
          'route_stops': [
            stop(id: 72, clientUuid: 'stop-uuid', status: 'FINISHED'),
            stop(id: 73),
          ],
        }, await pullContext(db));

        final linked = await stopWithServerId(72);
        expect(linked.routeStopId, 'stop-uuid');
        expect(linked.status, 'done');
        expect(linked.sequence, 2);
        expect((await stopWithServerId(73)).sequence, 3);
      },
    );

    test('stores the route position of a new stop and updates the one of a '
        'stored stop', () async {
      await seedStop('stop-1', serverId: 71, position: 1);

      await StopApplier(db).applyChanges({
        'route_stops': [stop(id: 71, position: 3), stop(id: 73, position: 1)],
      }, await pullContext(db));

      expect((await stopWithServerId(71)).position, 3);
      expect((await stopWithServerId(73)).position, 1);
    });

    test('keeps the local route order while the route has an unsent reorder, '
        'and still applies the other fields', () async {
      await seedStop('stop-1', serverId: 71, position: 2);
      await enqueueUnsent(db, PendingEntity.routeStopOrder, 'route-1');

      await StopApplier(db).applyChanges({
        'route_stops': [
          stop(id: 71, position: 5, status: 'FINISHED'),
          stop(id: 73, position: 1),
        ],
      }, await pullContext(db));

      final kept = await stopWithServerId(71);
      expect(kept.position, 2);
      expect(kept.status, 'done');
      // Not in the driver's order yet: it goes after the positioned stops.
      expect((await stopWithServerId(73)).position, isNull);
    });

    test('a rejected reorder no longer keeps the local route order', () async {
      await seedStop('stop-1', serverId: 71, position: 2);
      await enqueueUnsent(db, PendingEntity.routeStopOrder, 'route-1');
      await db
          .update(db.pendingChangeTable)
          .write(const PendingChangeTableCompanion(status: Value('rejected')));

      await StopApplier(db).applyChanges({
        'route_stops': [stop(id: 71, position: 5)],
      }, await pullContext(db));

      expect((await stopWithServerId(71)).position, 5);
    });

    test('keeps a stop with an unsent change', () async {
      await seedStop('stop-1', serverId: 71);
      await enqueueUnsent(db, PendingEntity.routeStop, 'stop-1');

      await StopApplier(db).applyChanges({
        'route_stops': [stop(id: 71, status: 'FINISHED')],
      }, await pullContext(db));

      expect((await stopWithServerId(71)).status, 'pending');
    });

    test('marks a requested visit, clears the mark and leaves it when the '
        'server sends no mark', () async {
      await seedStop('stop-1', serverId: 71);

      await StopApplier(db).applyChanges({
        'route_stops': [
          {
            ...stop(id: 71),
            'is_requested': true,
            'note': 'Llamar antes',
            'scheduled_visit_id': 5,
          },
        ],
      }, await pullContext(db));
      var row = await stopWithServerId(71);
      expect(row.isRequested, isTrue);
      expect(row.note, 'Llamar antes');
      expect(row.scheduledVisitId, 5);

      // An older server sends no mark: the stored one stays.
      await StopApplier(db).applyChanges({
        'route_stops': [stop(id: 71, status: 'FINISHED')],
      }, await pullContext(db));
      row = await stopWithServerId(71);
      expect(row.status, 'done');
      expect(row.isRequested, isTrue);
      expect(row.note, 'Llamar antes');
      expect(row.scheduledVisitId, 5);

      // The admin cancelled the visit on a preference stop.
      await StopApplier(db).applyChanges({
        'route_stops': [
          {
            ...stop(id: 71),
            'is_requested': false,
            'note': null,
            'scheduled_visit_id': null,
          },
        ],
      }, await pullContext(db));
      row = await stopWithServerId(71);
      expect(row.isRequested, isFalse);
      expect(row.note, isNull);
      expect(row.scheduledVisitId, isNull);
    });

    test('disables a stop created only for a cancelled visit', () async {
      await StopApplier(db).applyChanges({
        'route_stops': [
          {
            ...stop(id: 73),
            'is_requested': true,
            'note': 'Dejar en portería',
            'scheduled_visit_id': 6,
          },
        ],
      }, await pullContext(db));
      expect((await stopWithServerId(73)).enabled, isTrue);

      await StopApplier(db).applyChanges({
        'route_stops': [
          {...stop(id: 73), 'enabled': false},
        ],
      }, await pullContext(db));

      expect((await stopWithServerId(73)).enabled, isFalse);
    });

    test('a new stop without a mark is not requested', () async {
      await StopApplier(db).applyChanges({
        'route_stops': [stop(id: 73)],
      }, await pullContext(db));

      final row = await stopWithServerId(73);
      expect(row.isRequested, isFalse);
      expect(row.note, isNull);
      expect(row.scheduledVisitId, isNull);
    });

    test('stores the cover mark and the owner driver, clears them and leaves '
        'them when the server sends no mark', () async {
      await StopApplier(db).applyChanges({
        'route_stops': [
          {...stop(id: 73), 'is_cover': true, 'covered_driver_name': 'Pedro'},
        ],
      }, await pullContext(db));
      var row = await stopWithServerId(73);
      expect(row.isCover, isTrue);
      expect(row.coveredDriverName, 'Pedro');

      // An older server sends no mark: the stored one stays.
      await StopApplier(db).applyChanges({
        'route_stops': [stop(id: 73, status: 'FINISHED')],
      }, await pullContext(db));
      row = await stopWithServerId(73);
      expect(row.status, 'done');
      expect(row.isCover, isTrue);
      expect(row.coveredDriverName, 'Pedro');

      await StopApplier(db).applyChanges({
        'route_stops': [
          {...stop(id: 73), 'is_cover': false, 'covered_driver_name': null},
        ],
      }, await pullContext(db));
      row = await stopWithServerId(73);
      expect(row.isCover, isFalse);
      expect(row.coveredDriverName, isNull);
    });

    test('a new stop without a cover mark is an own stop', () async {
      await StopApplier(db).applyChanges({
        'route_stops': [stop(id: 73)],
      }, await pullContext(db));

      final row = await stopWithServerId(73);
      expect(row.isCover, isFalse);
      expect(row.coveredDriverName, isNull);
    });

    test('stores the day a stop was rescheduled from, clears it and leaves '
        'it when the server sends no key', () async {
      await StopApplier(db).applyChanges({
        'route_stops': [
          {
            ...stop(id: 73),
            'rescheduled_from_date': '2026-10-17',
            'rescheduled_from_stop_id': 40,
          },
        ],
      }, await pullContext(db));
      var row = await stopWithServerId(73);
      expect(row.rescheduledFromDate, DateTime(2026, 10, 17));
      // Display only: the original stop of another day is not linked.
      expect(row.rescheduledFromStopId, isNull);

      await StopApplier(db).applyChanges({
        'route_stops': [stop(id: 73, status: 'FINISHED')],
      }, await pullContext(db));
      row = await stopWithServerId(73);
      expect(row.rescheduledFromDate, DateTime(2026, 10, 17));

      await StopApplier(db).applyChanges({
        'route_stops': [
          {...stop(id: 73), 'rescheduled_from_date': null},
        ],
      }, await pullContext(db));
      row = await stopWithServerId(73);
      expect(row.rescheduledFromDate, isNull);
    });

    test('marks a stop the app added: a client uuid and no reschedule '
        '(S5)', () async {
      await seedStop('stop-from', serverId: 70);

      await StopApplier(db).applyChanges({
        'route_stops': [
          stop(id: 71, clientUuid: 'uuid-added'),
          stop(id: 72, clientUuid: 'uuid-moved', rescheduledFrom: 70),
          stop(id: 73),
          {...stop(id: 74)}..remove('client_uuid'),
        ],
      }, await pullContext(db));

      expect((await stopWithServerId(71)).addedByDriver, isTrue);
      expect((await stopWithServerId(72)).addedByDriver, isFalse);
      expect((await stopWithServerId(73)).addedByDriver, isFalse);
      expect((await stopWithServerId(74)).addedByDriver, isFalse);
    });

    test('does not mark a stop with an unsent change and keeps the mark when '
        'the server sends no client uuid (S5)', () async {
      await seedStop('stop-unsent', serverId: 71);
      await enqueueUnsent(db, PendingEntity.routeStop, 'stop-unsent');
      await seedStop('stop-added', serverId: 72);
      await (db.update(db.routeStopTable)
            ..where((t) => t.routeStopId.equals('stop-added')))
          .write(const RouteStopTableCompanion(addedByDriver: Value(true)));

      await StopApplier(db).applyChanges({
        'route_stops': [
          stop(id: 71, clientUuid: 'stop-unsent'),
          {...stop(id: 72, status: 'FINISHED')}..remove('client_uuid'),
        ],
      }, await pullContext(db));

      expect((await stopWithServerId(71)).addedByDriver, isFalse);
      final kept = await stopWithServerId(72);
      expect(kept.status, 'done');
      expect(kept.addedByDriver, isTrue);
    });

    test('skips a stop whose route or customer is not on the device', () async {
      await StopApplier(db).applyChanges({
        'route_stops': [
          stop(id: 74, routeId: 99),
          stop(id: 75, customerId: 99),
        ],
      }, await pullContext(db));

      expect(await db.select(db.routeStopTable).get(), isEmpty);
    });
  });

  group('bootstrap', () {
    test(
      'orders the stops as downloaded and links reschedules within the download',
      () async {
        final context = await bootstrapContext(db);
        context.ids.recordCustomer(11, 'cust-1');

        await StopApplier(db).replaceRoute('route-1', [
          stop(id: 72),
          stop(id: 71, rescheduledFrom: 72),
        ], context);

        final first = await stopWithServerId(72);
        final second = await stopWithServerId(71);
        expect(first.sequence, 1);
        expect(second.sequence, 2);
        expect(second.rescheduledFromStopId, first.routeStopId);
        expect(await context.ids.stop(71), second.routeStopId);
      },
    );

    test('stores the downloaded route position', () async {
      final context = await bootstrapContext(db);
      context.ids.recordCustomer(11, 'cust-1');

      await StopApplier(db).replaceRoute('route-1', [
        stop(id: 72, position: 1),
        stop(id: 71),
      ], context);

      expect((await stopWithServerId(72)).position, 1);
      expect((await stopWithServerId(71)).position, isNull);
    });

    test('keeps the local route order of a stored stop while the route has '
        'an unsent reorder', () async {
      await seedStop('stop-1', serverId: 71, position: 2);
      await enqueueUnsent(db, PendingEntity.routeStopOrder, 'route-1');
      final context = await bootstrapContext(db);
      context.ids.recordCustomer(11, 'cust-1');

      await StopApplier(
        db,
      ).replaceRoute('route-1', [stop(id: 71, position: 9)], context);

      expect((await stopWithServerId(71)).position, 2);
    });

    test('stores the requested visit mark and its note', () async {
      final context = await bootstrapContext(db);
      context.ids.recordCustomer(11, 'cust-1');

      await StopApplier(db).replaceRoute('route-1', [
        {...stop(id: 71), 'is_requested': true, 'note': 'Tocar timbre 2'},
        {...stop(id: 72), 'is_requested': false, 'note': null},
        stop(id: 73),
      ], context);

      final requested = await stopWithServerId(71);
      expect(requested.isRequested, isTrue);
      expect(requested.note, 'Tocar timbre 2');
      for (final id in [72, 73]) {
        final row = await stopWithServerId(id);
        expect(row.isRequested, isFalse);
        expect(row.note, isNull);
      }
    });

    test('stores the cover mark and the owner driver; a missing key leaves '
        'the stored values', () async {
      await seedStop('stop-1', serverId: 73);
      await (db.update(
        db.routeStopTable,
      )..where((t) => t.routeStopId.equals('stop-1'))).write(
        const RouteStopTableCompanion(
          isCover: Value(true),
          coveredDriverName: Value('Luis'),
        ),
      );
      final context = await bootstrapContext(db);
      context.ids.recordCustomer(11, 'cust-1');

      await StopApplier(db).replaceRoute('route-1', [
        {...stop(id: 71), 'is_cover': true, 'covered_driver_name': 'Pedro'},
        {...stop(id: 72), 'is_cover': false, 'covered_driver_name': null},
        stop(id: 73),
      ], context);

      final covered = await stopWithServerId(71);
      expect(covered.isCover, isTrue);
      expect(covered.coveredDriverName, 'Pedro');
      final own = await stopWithServerId(72);
      expect(own.isCover, isFalse);
      expect(own.coveredDriverName, isNull);
      final untouched = await stopWithServerId(73);
      expect(untouched.isCover, isTrue);
      expect(untouched.coveredDriverName, 'Luis');
    });

    test('stores the day a stop was rescheduled from', () async {
      final context = await bootstrapContext(db);
      context.ids.recordCustomer(11, 'cust-1');

      await StopApplier(db).replaceRoute('route-1', [
        {...stop(id: 71), 'rescheduled_from_date': '2026-10-17'},
        stop(id: 72),
      ], context);

      expect(
        (await stopWithServerId(71)).rescheduledFromDate,
        DateTime(2026, 10, 17),
      );
      expect((await stopWithServerId(72)).rescheduledFromDate, isNull);
    });

    test('marks a stop the app added: a client uuid and no reschedule; a '
        'missing key leaves the stored mark (S5)', () async {
      await seedStop('stop-1', serverId: 74);
      await (db.update(db.routeStopTable)
            ..where((t) => t.routeStopId.equals('stop-1')))
          .write(const RouteStopTableCompanion(addedByDriver: Value(true)));
      final context = await bootstrapContext(db);
      context.ids.recordCustomer(11, 'cust-1');

      await StopApplier(db).replaceRoute('route-1', [
        stop(id: 70),
        stop(id: 71, clientUuid: 'uuid-added'),
        stop(id: 72, clientUuid: 'uuid-moved', rescheduledFrom: 70),
        stop(id: 73),
        {...stop(id: 74)}..remove('client_uuid'),
        {...stop(id: 75)}..remove('client_uuid'),
      ], context);

      expect((await stopWithServerId(71)).addedByDriver, isTrue);
      expect((await stopWithServerId(72)).addedByDriver, isFalse);
      expect((await stopWithServerId(73)).addedByDriver, isFalse);
      expect((await stopWithServerId(74)).addedByDriver, isTrue);
      expect((await stopWithServerId(75)).addedByDriver, isFalse);
    });

    test('skips a stop whose customer is not in the same download', () async {
      await StopApplier(
        db,
      ).replaceRoute('route-1', [stop(id: 71)], await bootstrapContext(db));

      expect(await db.select(db.routeStopTable).get(), isEmpty);
    });

    group('links a stop the app created by its client uuid (S7)', () {
      Future<PullContext> context() async {
        final context = await bootstrapContext(db);
        context.ids.recordCustomer(11, 'cust-1');
        return context;
      }

      Future<List<RouteStopTableData>> allStops() =>
          db.select(db.routeStopTable).get();

      test('updates the local stop in place and stores the server id; its '
          'visit still points to it', () async {
        await seedStop('local-1');
        await db
            .into(db.visitTable)
            .insert(
              VisitTableCompanion.insert(
                visitId: const Value('visit-1'),
                routeStopId: 'local-1',
                customerId: 'cust-1',
                visitType: 'delivery',
                arrived_at: DateTime(2026, 10, 19, 10),
              ),
            );

        await StopApplier(db).replaceRoute('route-1', [
          stop(id: 70),
          stop(id: 71, clientUuid: 'local-1', status: 'FINISHED'),
        ], await context());

        final rows = await allStops();
        expect(rows, hasLength(2));
        final linked = rows.singleWhere((r) => r.routeStopId == 'local-1');
        expect(linked.serverId, 71);
        expect(linked.status, 'done');
        expect(linked.sequence, 2);
        expect(linked.scheduledTime, '09:30:00');
        expect(linked.addedByDriver, isTrue);
        final visit = await (db.select(
          db.visitTable,
        )..where((t) => t.visitId.equals('visit-1'))).getSingle();
        expect(visit.routeStopId, 'local-1');
      });

      test('a stop with an unsent change keeps its local fields and is not '
          'duplicated', () async {
        await seedStop('local-1');
        await enqueueUnsent(db, PendingEntity.routeStop, 'local-1');
        final ctx = await context();

        await StopApplier(db).replaceRoute('route-1', [
          stop(id: 71, clientUuid: 'local-1', status: 'FINISHED'),
        ], ctx);

        final rows = await allStops();
        expect(rows, hasLength(1));
        expect(rows.single.routeStopId, 'local-1');
        expect(rows.single.status, 'pending');
        expect(await ctx.ids.stop(71), 'local-1');
      });

      test('a null or missing client uuid keeps matching by server id or '
          'inserting', () async {
        await seedStop('local-1');
        await seedStop('stored-1', serverId: 72, sequence: 2);

        await StopApplier(db).replaceRoute('route-1', [
          stop(id: 71),
          {...stop(id: 72)}..remove('client_uuid'),
          {...stop(id: 73)}..remove('client_uuid'),
        ], await context());

        final rows = await allStops();
        expect(rows, hasLength(4));
        final local = rows.singleWhere((r) => r.routeStopId == 'local-1');
        expect(local.serverId, isNull);
        expect((await stopWithServerId(71)).routeStopId, isNot('local-1'));
        expect((await stopWithServerId(72)).routeStopId, 'stored-1');
        expect((await stopWithServerId(73)).routeStopId, isNot('local-1'));
      });

      test('the server id takes precedence over the client uuid', () async {
        await seedStop('stored-1', serverId: 71);
        await seedStop('local-1', sequence: 2);

        await StopApplier(db).replaceRoute('route-1', [
          stop(id: 71, clientUuid: 'local-1'),
        ], await context());

        expect((await stopWithServerId(71)).routeStopId, 'stored-1');
        expect(await allStops(), hasLength(2));
      });

      test('a local stop of another route is linked and moved to the '
          'downloaded route', () async {
        await seedRoute(db, id: 'route-2', serverId: 8, date: '2026-10-18');
        await db
            .into(db.routeStopTable)
            .insert(
              RouteStopTableCompanion.insert(
                routeStopId: const Value('local-1'),
                routeId: 'route-2',
                customerId: 'cust-1',
                sequence: 1,
                scheduledAt: DateTime(2026, 10, 18),
              ),
            );

        await StopApplier(db).replaceRoute('route-1', [
          stop(id: 71, clientUuid: 'local-1'),
        ], await context());

        final rows = await allStops();
        expect(rows, hasLength(1));
        expect(rows.single.routeStopId, 'local-1');
        expect(rows.single.routeId, 'route-1');
        expect(rows.single.serverId, 71);
        expect(rows.single.scheduledAt, DateTime(2026, 10, 19, 9, 30));
      });

      test('running the same bootstrap twice adds no stop', () async {
        await seedStop('local-1');
        final stops = [stop(id: 70), stop(id: 71, clientUuid: 'local-1')];

        await StopApplier(db).replaceRoute('route-1', stops, await context());
        final first = await allStops();
        await StopApplier(db).replaceRoute('route-1', stops, await context());
        final second = await allStops();

        expect(second, hasLength(2));
        expect(
          second.map((r) => (r.routeStopId, r.serverId, r.sequence)).toSet(),
          first.map((r) => (r.routeStopId, r.serverId, r.sequence)).toSet(),
        );
        expect(
          second.singleWhere((r) => r.routeStopId == 'local-1').serverId,
          71,
        );
      });
    });
  });
}
