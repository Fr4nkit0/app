import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/route/data/repositories/drift_route_repository.dart';
import 'package:app/features/route/domain/usecases/visit_now.usecase.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';

/// S3: "Visitar ahora" on the customer profile adds the customer to today's
/// route (ADR 0005 placement) or goes to the stop it already has there.
void main() {
  late AppDatabase db;
  late DriftRouteRepository routes;

  final now = DateTime(2026, 12, 2, 10, 30, 45);
  const today = '2026-12-02';

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    routes = DriftRouteRepository(db, now: () => now);
    for (final id in ['c-old', 'c-new']) {
      await db
          .into(db.customerTable)
          .insert(
            CustomerTableCompanion.insert(
              customerId: drift.Value(id),
              name: id,
            ),
          );
    }
    await db
        .into(db.customerAddressTable)
        .insert(
          CustomerAddressTableCompanion.insert(
            addressId: const drift.Value('a-new'),
            customerId: const drift.Value('c-new'),
            street: const drift.Value('Belgrano 1200'),
            isPrimary: const drift.Value(true),
          ),
        );
  });
  tearDown(() => db.close());

  Future<void> addRoute({
    String id = 'r-1',
    int? serverId = 7,
    String date = today,
  }) => db
      .into(db.routeTable)
      .insert(
        RouteTableCompanion.insert(
          routeId: drift.Value(id),
          route_date: date,
          serverId: drift.Value(serverId),
        ),
      );

  Future<void> addStop(
    String id, {
    String customerId = 'c-old',
    String routeId = 'r-1',
    int sequence = 1,
    String status = 'pending',
    bool enabled = true,
  }) => db
      .into(db.routeStopTable)
      .insert(
        RouteStopTableCompanion.insert(
          routeStopId: drift.Value(id),
          routeId: routeId,
          customerId: customerId,
          sequence: sequence,
          position: drift.Value(sequence),
          scheduledAt: DateTime(2026, 12, 2, 8),
          serverId: drift.Value(70 + sequence),
          status: drift.Value(status),
          enabled: drift.Value(enabled),
          visitedAt: drift.Value(
            status == 'pending' ? null : DateTime(2026, 12, 2, 9),
          ),
        ),
      );

  VisitNowUseCase useCase() => VisitNowUseCase(
    stops: routes,
    transaction: driftTransactionRunner(db),
    now: () => now,
  );

  Future<List<RouteStopTableData>> stopRows() =>
      db.select(db.routeStopTable).get();
  Future<List<PendingChangeTableData>> pending() =>
      db.select(db.pendingChangeTable).get();

  group('todayStopIdOf', () {
    test('answers the customer stop on an enabled route of today', () async {
      await addRoute();
      await addStop('s-1');
      await addStop('s-2', customerId: 'c-new', sequence: 2, status: 'done');

      expect(await routes.todayStopIdOf('c-new'), 's-2');
      expect(await routes.todayStopIdOf('c-old'), 's-1');
    });

    test('ignores disabled stops and stops of another day', () async {
      await addRoute();
      await addRoute(id: 'r-old', serverId: 6, date: '2026-12-01');
      await addStop('s-off', customerId: 'c-new', enabled: false);
      await addStop('s-past', customerId: 'c-new', routeId: 'r-old');

      expect(await routes.todayStopIdOf('c-new'), isNull);
    });

    test('prefers the pending stop when the customer has several', () async {
      await addRoute();
      await addStop('s-done', customerId: 'c-new', status: 'done');
      await addStop('s-open', customerId: 'c-new', sequence: 2);

      expect(await routes.todayStopIdOf('c-new'), 's-open');
    });
  });

  test(
    'a customer with a stop today goes to it and nothing is written',
    () async {
      await addRoute();
      await addStop('s-1');
      await addStop('s-2', customerId: 'c-new', sequence: 2, status: 'done');
      final stopsBefore = await stopRows();

      final result = await useCase().execute('c-new');

      expect(result, isA<VisitNowExistingStop>());
      expect((result as VisitNowExistingStop).stopId, 's-2');
      expect(await stopRows(), stopsBefore);
      expect(await pending(), isEmpty);
    },
  );

  test('a customer without a stop today is added to today\'s route as a '
      'pending stop, queued with the route order', () async {
    await addRoute();
    await addStop('s-1', status: 'done');
    await addStop('s-2', sequence: 2);

    final result = await useCase().execute('c-new');

    expect(result, isA<VisitNowAddedStop>());
    final stopId = (result as VisitNowAddedStop).stopId;
    final row = await (db.select(
      db.routeStopTable,
    )..where((t) => t.routeStopId.equals(stopId))).getSingle();
    expect(row.customerId, 'c-new');
    expect(row.routeId, 'r-1');
    expect(row.status, 'pending');
    expect(row.customerAddressId, 'a-new');
    // The stop starts at the minute of the tap.
    expect(row.scheduledAt, DateTime(2026, 12, 2, 10, 30));
    expect(row.scheduledTime, '10:30:00');
    expect(
      (await stopRows()).where((s) => s.customerId == 'c-new'),
      hasLength(1),
    );

    final changes = await pending();
    expect(changes.map((c) => (c.entity, c.entityId, c.action)), [
      (PendingEntity.routeStop.wireName, stopId, PendingAction.insert.wireName),
      (
        PendingEntity.routeStopOrder.wireName,
        'r-1',
        PendingAction.update.wireName,
      ),
    ]);
    // Placed right after the stop closed last (ADR 0005), today only.
    final day = await routes.watchDayStops().first;
    expect(
      {for (final s in day) s.id: s.routeNumber},
      {'s-1': 1, stopId: 2, 's-2': 3},
    );
    expect(changes.last.payload, contains('"applyToTemplate":false'));
  });

  test('a second tap goes to the stop the first one added', () async {
    await addRoute();
    final first = await useCase().execute('c-new') as VisitNowAddedStop;
    final changes = await pending();

    final second = await useCase().execute('c-new');

    expect(second, isA<VisitNowExistingStop>());
    expect((second as VisitNowExistingStop).stopId, first.stopId);
    expect(
      (await stopRows()).where((s) => s.customerId == 'c-new'),
      hasLength(1),
    );
    expect(await pending(), changes);
  });

  for (final (label, setUpRoute) in [
    ('no route of today', () async {}),
    (
      'a route of today the server does not have yet',
      () => addRoute(serverId: null),
    ),
    ('only a route of another day', () => addRoute(date: '2026-12-01')),
  ]) {
    test('with $label: noRouteToday and nothing is written', () async {
      await setUpRoute();

      final result = await useCase().execute('c-new');

      expect(result, isA<VisitNowNoRouteToday>());
      expect(await stopRows(), isEmpty);
      expect(await pending(), isEmpty);
    });
  }
}
