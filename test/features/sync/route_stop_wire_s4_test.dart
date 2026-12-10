import 'dart:convert';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/push/route_stop_pusher.dart';

/// field-test-6 S4 (L4): the wire shape of route_stops the app creates.
void main() {
  late AppDatabase db;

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
        .into(db.routeTable)
        .insert(
          RouteTableCompanion.insert(
            routeId: const drift.Value('r-1'),
            route_date: '2026-12-09',
            serverId: const drift.Value(7),
          ),
        );
    await db
        .into(db.routeStopTable)
        .insert(
          RouteStopTableCompanion.insert(
            routeStopId: const drift.Value('orig'),
            routeId: 'r-1',
            customerId: 'c-1',
            sequence: 1,
            scheduledAt: DateTime(2026, 12, 9, 9),
            scheduledTime: const drift.Value('09:00:00'),
            serverId: const drift.Value(70),
          ),
        );
    await db
        .into(db.routeStopTable)
        .insert(
          RouteStopTableCompanion.insert(
            routeStopId: const drift.Value('orig-local'),
            routeId: 'r-1',
            customerId: 'c-1',
            sequence: 2,
            scheduledAt: DateTime(2026, 12, 9, 9),
            scheduledTime: const drift.Value('09:00:00'),
          ),
        );
  });
  tearDown(() => db.close());

  Future<void> stop(String id, {String? time, String? from}) => db
      .into(db.routeStopTable)
      .insert(
        RouteStopTableCompanion.insert(
          routeStopId: drift.Value(id),
          routeId: 'r-1',
          customerId: 'c-1',
          sequence: 9,
          scheduledAt: DateTime(2026, 12, 9),
          scheduledTime: drift.Value(time),
          rescheduledFromStopId: drift.Value(from),
        ),
      );

  var nextId = 1;
  PendingChange change(
    String id, [
    PendingAction action = PendingAction.insert,
  ]) => PendingChange(
    id: nextId++,
    entity: PendingEntity.routeStop,
    entityId: id,
    action: action,
    status: PendingStatus.pending,
    createdAt: DateTime(2026, 12, 9, 10),
  );

  Future<String> wire(List<PendingChange> changes) async {
    final plan = await RouteStopPusher(db).plan(changes);
    return jsonEncode({
      'records': [for (final r in plan.records) r.body],
      'rejections': [for (final r in plan.rejections) r.reason],
      'settled': plan.settled.length,
    });
  }

  test('A same-day reschedule with a time', () async {
    await stop('a', time: '16:30:00', from: 'orig');
    expect(
      await wire([change('a')]),
      r'{"records":[{"uuid":"a","rescheduled_from_id":70,"scheduled_time":"16:30"}],"rejections":[],"settled":0}',
    );
  });
  test('B same-day reschedule without a time', () async {
    await stop('b', from: 'orig');
    expect(
      await wire([change('b')]),
      r'{"records":[{"uuid":"b","rescheduled_from_id":70,"scheduled_time":null}],"rejections":[],"settled":0}',
    );
  });
  test('C new customer stop with a time', () async {
    await stop('c', time: '11:05:00');
    expect(
      await wire([change('c')]),
      r'{"records":[{"uuid":"c","route_id":7,"customer_id":10,"scheduled_time":"11:05"}],"rejections":[],"settled":0}',
    );
  });
  test('D new customer stop without a time', () async {
    await stop('d');
    expect(
      await wire([change('d')]),
      r'{"records":[],"rejections":["La parada no tiene horario."],"settled":0}',
    );
  });
  test('E reschedule without a time from a stop not on the server', () async {
    await stop('e', from: 'orig-local');
    expect(
      await wire([change('e')]),
      r'{"records":[{"uuid":"e","rescheduled_from_uuid":"orig-local","scheduled_time":null}],"rejections":[],"settled":0}',
    );
  });
  test('F time with seconds is cut to H:i', () async {
    await stop('f', time: '07:05:59', from: 'orig');
    expect(
      await wire([change('f')]),
      r'{"records":[{"uuid":"f","rescheduled_from_id":70,"scheduled_time":"07:05"}],"rejections":[],"settled":0}',
    );
  });
  test('G update of a stop without a time is settled', () async {
    await stop('g', from: 'orig');
    expect(
      await wire([change('g', PendingAction.update)]),
      r'{"records":[],"rejections":[],"settled":1}',
    );
  });
  test('H deleted locally', () async {
    expect(
      await wire([change('missing')]),
      r'{"records":[],"rejections":["La parada ya no existe en el dispositivo."],"settled":0}',
    );
  });
}
