import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/route/data/repositories/drift_route_repository.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/route_stop_filter.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/domain/rescheduled_stop_groups.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/route/presentation/widgets/stop_reschedule_label.dart';
import 'package:app/features/sync/sync_service.dart';

import '../../support/fake_http_adapter.dart';

String _today() {
  final d = DateTime.now();
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

const _entities = [
  'routes',
  'route_stops',
  'route_inventories',
  'customers',
  'customer_addresses',
  'customer_preferences',
  'customer_agreements',
  'customer_balances',
  'customer_container_balances',
  'products',
  'container_types',
  'payment_methods',
  'visit_outcomes',
  'sale_cancellations',
  'payment_cancellations',
];

Map<String, dynamic> _bootstrap() => {
  'data': {
    'route': {'id': 7, 'date': _today(), 'status': 'IN_PROGRESS'},
    'stops': [
      {
        'id': 71,
        'route_id': 7,
        'customer_id': 11,
        'address_id': null,
        'scheduled_time': '09:30:00',
        'is_rescheduled_from': null,
        'status': 'RESCHEDULED',
        'position': 1,
      },
      {
        'id': 74,
        'route_id': 7,
        'customer_id': 11,
        'address_id': null,
        'scheduled_time': null,
        'is_rescheduled_from': 71,
        'status': 'PENDING',
        'position': 2,
      },
      {
        'id': 75,
        'route_id': 7,
        'customer_id': 12,
        'address_id': null,
        'scheduled_time': '11:00:00',
        'is_rescheduled_from': null,
        'status': 'PENDING',
        'position': 3,
      },
    ],
    'truck_inventory': [],
    'customers': [
      {'id': 11, 'client_uuid': 'cust-11', 'name': 'Ana', 'phone_number': null},
      {
        'id': 12,
        'client_uuid': 'cust-12',
        'name': 'Beto',
        'phone_number': null,
      },
    ],
    'products': [],
    'container_types': [],
    'payment_methods': [],
    'visit_outcomes': [],
    'server_time': '2026-10-19T12:00:00+00:00',
  },
  'message': null,
};

/// field-test-6 S4 / L4: stops without a time arriving from the server and
/// a local same-day reschedule without a time.
void main() {
  late AppDatabase db;
  late SyncService service;
  late List<Map<String, dynamic>> pages;
  late DriftRouteRepository routes;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    pages = [];
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = FakeHttpAdapter((options) {
        if (options.path == '/sync/bootstrap') {
          return FakeHttpAdapter.json(200, _bootstrap());
        }
        final page = int.parse('${options.queryParameters['page'] ?? 1}');
        return FakeHttpAdapter.json(200, pages[page - 1]);
      });
    service = SyncService(dio, db);
    await service.bootstrap();
    routes = DriftRouteRepository(db);
  });
  tearDown(() => db.close());

  Future<RouteStopTableData> row({int? serverId, String? id}) =>
      (db.select(db.routeStopTable)..where(
            (t) => serverId != null
                ? t.serverId.equals(serverId)
                : t.routeStopId.equals(id!),
          ))
          .getSingle();

  void expectNoPlaceholder(RouteStop s) {
    final texts = [s.timeLabel, StopRescheduleLabel.textFor(s)];
    for (final t in texts) {
      expect(t ?? '', isNot(contains('00:00')));
      expect(t ?? '', isNot(contains('null')));
    }
  }

  test('bootstrap: a replacement without a time applies with no time, at '
      'the route day midnight, and is not next', () async {
    final r74 = await row(serverId: 74);
    expect(r74.scheduledTime, isNull);
    final day = DateTime.parse(_today());
    expect(r74.scheduledAt, DateTime(day.year, day.month, day.day));
    expect(r74.rescheduledFromStopId, (await row(serverId: 71)).routeStopId);

    final stops = await routes.watchDayStops().first;
    final rep = stops.singleWhere((s) => s.id == r74.routeStopId);
    expect(rep.hasScheduledTime, isFalse);
    expect(rep.timeLabel, isNull);
    expect(StopRescheduleLabel.textFor(rep), 'Reprogramada');
    expectNoPlaceholder(rep);

    final container = ProviderContainer(
      overrides: [routeRepositoryProvider.overrideWithValue(routes)],
    );
    addTearDown(container.dispose);
    final sub = container.listen(nextStopProvider, (_, _) {});
    addTearDown(sub.close);
    await container.read(routeAllStopsProvider.future);
    expect(
      container.read(nextStopProvider)?.id,
      (await row(serverId: 75)).routeStopId,
    );

    final rescheduled = stops
        .where((s) => RouteStopFilter.hasStatus(s, StopStatus.rescheduled))
        .toList();
    final groups = groupRescheduledStops(rescheduled);
    expect(groups.map((g) => g.day), [null]);
    expect(groups.single.stops.map((s) => s.id), [r74.routeStopId]);
  });

  test('local reschedule without a time, then the pull brings it back with '
      'scheduled_time null: applies cleanly', () async {
    final s75 = (await row(serverId: 75)).routeStopId;
    final newId = await routes.rescheduleStop(s75, null);
    // As after the push was accepted.
    await db.delete(db.pendingChangeTable).go();
    await (db.update(db.routeStopTable)
          ..where((t) => t.routeStopId.equals(newId)))
        .write(const RouteStopTableCompanion(serverId: Value(90)));

    pages = [
      {
        'data': {
          for (final e in _entities) e: const [],
          'route_stops': [
            {
              'id': 75,
              'route_id': 7,
              'customer_id': 12,
              'address_id': null,
              'scheduled_time': '11:00:00',
              'is_rescheduled_from': null,
              'status': 'RESCHEDULED',
              'enabled': true,
              'position': 3,
            },
            {
              'id': 90,
              'client_uuid': newId,
              'route_id': 7,
              'customer_id': 12,
              'address_id': null,
              'scheduled_time': null,
              'is_rescheduled_from': 75,
              'status': 'PENDING',
              'enabled': true,
              'position': 4,
            },
          ],
        },
        'meta': {
          'page': 1,
          'per_page': 200,
          'is_last_page': true,
          'until': '2026-10-19T13:00:00+00:00',
          'cursor': '2026-10-19T12:59:55+00:00',
        },
        'message': null,
      },
    ];
    await service.pull();

    final r = await row(id: newId);
    expect(r.serverId, 90);
    expect(r.scheduledTime, isNull);
    final day = DateTime.parse(_today());
    expect(r.scheduledAt, DateTime(day.year, day.month, day.day));
    expect(r.rescheduledFromStopId, s75);
    expect((await db.select(db.routeStopTable).get()).length, 4);

    final stops = await routes.watchDayStops().first;
    final rep = stops.singleWhere((s) => s.id == newId);
    expect(rep.hasScheduledTime, isFalse);
    expect(rep.rescheduledFromAt, isNotNull); // original had 11:00
    expect(StopRescheduleLabel.textFor(rep), 'Reprogramada');
    expectNoPlaceholder(rep);
    // Visited later: names the original's real time, never 00:00.
    final visited = rep.copyWith(status: StopStatus.done);
    expect(
      StopRescheduleLabel.textFor(visited),
      'Reprogramada desde las 11:00',
    );
    for (final s in stops) {
      expectNoPlaceholder(s);
    }
  });

  test('a replacement without a time from a replacement without a time '
      'names no time', () async {
    final s75 = (await row(serverId: 75)).routeStopId;
    final first = await routes.rescheduleStop(s75, null);
    final second = await routes.rescheduleStop(first, null);
    final stops = await routes.watchDayStops().first;
    expect(stops.map((s) => s.id), isNot(contains(first)));
    final rep = stops.singleWhere((s) => s.id == second);
    expect(rep.rescheduledFromAt, isNull);
    expectNoPlaceholder(rep);
    expectNoPlaceholder(rep.copyWith(status: StopStatus.done));
  });
}
