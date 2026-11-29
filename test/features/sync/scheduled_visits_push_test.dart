import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/route/data/repositories/drift_route_repository.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';
import 'package:app/features/visits/domain/reschedule_time.dart';

import '../../support/fake_http_adapter.dart';

typedef Json = Map<String, dynamic>;

/// Accepts every record unless [answer] says otherwise.
class _FakeServer {
  final List<Json> pushBodies = [];
  Json? Function(String entity, Json record)? answer;
  bool silent = false;
  int _nextId = 500;

  Future<ResponseBody> handle(RequestOptions options) async {
    final body = Map<String, dynamic>.from(options.data as Map);
    pushBodies.add(body);
    if (silent) {
      return FakeHttpAdapter.json(200, {'data': <String, dynamic>{}});
    }
    return FakeHttpAdapter.json(200, {
      'data': {
        for (final entity in ['route_stops', 'scheduled_visits'])
          entity: [
            for (final r in (body[entity] as List? ?? const []))
              answer?.call(entity, Map<String, dynamic>.from(r as Map)) ??
                  {
                    'uuid': (r as Map)['uuid'],
                    'status': 'accepted',
                    'server_id': ++_nextId,
                  },
          ],
      },
      'message': null,
    });
  }
}

String _date(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

void main() {
  late AppDatabase db;
  late _FakeServer server;
  late SyncEngine engine;
  late DriftRouteRepository routes;
  final now = DateTime.now();
  final wednesday = DateTime(now.year, now.month, now.day + 2);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    server = _FakeServer();
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = FakeHttpAdapter(server.handle);
    engine = SyncEngine(dio: dio, db: db, sync: SyncService(dio, db));
    routes = DriftRouteRepository(db);

    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-1'),
            name: 'Kiosco Norte',
            serverId: const drift.Value(10),
          ),
        );
    await db
        .into(db.routeTable)
        .insert(
          RouteTableCompanion.insert(
            routeId: const drift.Value('r-1'),
            route_date: _date(now),
            serverId: const drift.Value(7),
          ),
        );
    await db
        .into(db.routeStopTable)
        .insert(
          RouteStopTableCompanion.insert(
            routeStopId: const drift.Value('s-1'),
            routeId: 'r-1',
            customerId: 'c-1',
            sequence: 1,
            scheduledAt: DateTime(now.year, now.month, now.day, 9),
            serverId: const drift.Value(70),
          ),
        );
  });

  tearDown(() => db.close());

  Future<List<PendingChangeTableData>> visitChanges() =>
      (db.select(db.pendingChangeTable)..where(
            (t) => t.entity.equals(PendingEntity.scheduledVisit.wireName),
          ))
          .get();

  Future<ScheduledVisitTableData> scheduled(String id) => (db.select(
    db.scheduledVisitTable,
  )..where((t) => t.scheduledVisitId.equals(id))).getSingle();

  List<Map> sentVisits([int push = 0]) => [
    for (final r in server.pushBodies[push]['scheduled_visits'] as List)
      r as Map,
  ];

  test('sends the origin stop by server id, the day and the time, and keeps '
      'the server id', () async {
    final id = await routes.rescheduleStopToDay(
      's-1',
      DayReschedule(wednesday, hour: 9, minute: 5),
    );

    await engine.push();

    expect(sentVisits(), [
      {
        'uuid': id,
        'rescheduled_from_id': 70,
        'date': _date(wednesday),
        'scheduled_time': '09:05',
      },
    ]);
    expect((await scheduled(id)).serverId, isNotNull);
    expect((await visitChanges()).single.status, 'sent');
  });

  test('without a time it sends no scheduled_time', () async {
    final id = await routes.rescheduleStopToDay(
      's-1',
      DayReschedule(wednesday),
    );

    await engine.push();

    expect(sentVisits(), [
      {'uuid': id, 'rescheduled_from_id': 70, 'date': _date(wednesday)},
    ]);
  });

  test('an origin stop the server does not know yet travels by uuid, after '
      'the stop itself', () async {
    final later = await routes.rescheduleStop(
      's-1',
      DateTime.now().add(const Duration(minutes: 1)),
    );
    final id = await routes.rescheduleStopToDay(
      later,
      DayReschedule(wednesday),
    );

    await engine.push();

    final body = server.pushBodies.single;
    final keys = body.keys.toList();
    expect(
      keys.indexOf('route_stops'),
      lessThan(keys.indexOf('scheduled_visits')),
    );
    expect(sentVisits().single, {
      'uuid': id,
      'rescheduled_from_uuid': later,
      'date': _date(wednesday),
    });
  });

  test(
    'a visit the server did not answer is resent with the same uuid',
    () async {
      final id = await routes.rescheduleStopToDay(
        's-1',
        DayReschedule(wednesday),
      );

      server.silent = true;
      await engine.push();
      expect((await visitChanges()).single.status, 'pending');

      server.silent = false;
      await engine.push();

      expect(sentVisits(1).single['uuid'], id);
      expect((await visitChanges()).single.status, 'sent');
    },
  );

  test('a rejected visit keeps the server reason, stops showing as '
      'rescheduled and leaves the origin absent', () async {
    final id = await routes.rescheduleStopToDay(
      's-1',
      DayReschedule(wednesday),
    );
    server.answer = (entity, record) => entity == 'scheduled_visits'
        ? {
            'uuid': record['uuid'],
            'status': 'rejected',
            'error': 'La parada ya fue reprogramada.',
          }
        : null;

    await engine.push();

    final change = (await visitChanges()).single;
    expect(change.entityId, id);
    expect(change.status, 'rejected');
    expect(change.rejectionReason, 'La parada ya fue reprogramada.');
    final origin = (await routes.watchDayStops().first).single;
    expect(origin.rescheduledToDay, isNull);
    expect(origin.status, StopStatus.absent);
  });
}
