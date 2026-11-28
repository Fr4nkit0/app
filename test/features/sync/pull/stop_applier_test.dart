import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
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

    test('skips a stop whose customer is not in the same download', () async {
      await StopApplier(
        db,
      ).replaceRoute('route-1', [stop(id: 71)], await bootstrapContext(db));

      expect(await db.select(db.routeStopTable).get(), isEmpty);
    });
  });
}
