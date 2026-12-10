import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/data/repositories/drift.customer.repository.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/domain/models/customer.address.dart';
import 'package:app/features/customers/domain/models/customer.preference.dart';
import 'package:app/features/customers/domain/usecases/create.customer.usecase.dart';
import 'package:app/features/customers/domain/usecases/create_customer_for_today.usecase.dart';
import 'package:app/features/route/data/repositories/drift_route_repository.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/push/route_stop_pusher.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';

import '../../support/fake_http_adapter.dart';

typedef Json = Map<String, dynamic>;

/// field-test-4 S7 with the server contract of L10: the customer, its
/// preference, its stop of today and the route's order travel in one push.
void main() {
  late AppDatabase db;
  late SyncEngine engine;
  late DriftRouteRepository routes;
  late PendingChangeRepository queue;
  late List<Json> pushBodies;
  late Json? Function(String entity, Json record)? answer;

  final now = DateTime(2026, 12, 2, 10, 30);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    pushBodies = [];
    answer = null;
    var nextId = 900;
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = FakeHttpAdapter((options) async {
        final body = Map<String, dynamic>.from(options.data as Map);
        pushBodies.add(body);
        return FakeHttpAdapter.json(200, {
          'data': {
            for (final MapEntry(key: entity, value: records) in body.entries)
              entity: [
                for (final r in records as List)
                  answer?.call(entity, Map<String, dynamic>.from(r as Map)) ??
                      {
                        'uuid': (r as Map)['uuid'],
                        'status': 'accepted',
                        'server_id': entity == 'route_stop_orders'
                            ? r['route_id']
                            : ++nextId,
                        'review_reasons': <String>[],
                      },
              ],
          },
          'message': null,
        });
      });
    engine = SyncEngine(
      dio: dio,
      db: db,
      sync: SyncService(dio, db),
      now: () => now,
    );
    routes = DriftRouteRepository(db, now: () => now);
    queue = DriftPendingChangeRepository(db);

    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-old'),
            name: 'Kiosco Norte',
            serverId: const drift.Value(10),
          ),
        );
    await db
        .into(db.routeTable)
        .insert(
          RouteTableCompanion.insert(
            routeId: const drift.Value('r-1'),
            route_date: '2026-12-02',
            serverId: const drift.Value(7),
          ),
        );
    // Stops 1 to 4 visited, in order; 5 pending.
    for (var i = 1; i <= 5; i++) {
      await db
          .into(db.routeStopTable)
          .insert(
            RouteStopTableCompanion.insert(
              routeStopId: drift.Value('s-$i'),
              routeId: 'r-1',
              customerId: 'c-old',
              sequence: i,
              position: drift.Value(i),
              scheduledAt: DateTime(2026, 12, 2, 8),
              serverId: drift.Value(70 + i),
              status: drift.Value(i <= 4 ? 'done' : 'pending'),
              visitedAt: drift.Value(
                i <= 4 ? DateTime(2026, 12, 2, 9, i) : null,
              ),
            ),
          );
    }
  });
  tearDown(() => db.close());

  Future<String> signUpForToday() async {
    final result =
        await CreateCustomerForTodayUseCase(
          createCustomer: CreateCustomerUseCase(
            customerRepository: DriftCustomerRepository(db),
            transaction: driftTransactionRunner(db),
            now: () => now,
          ),
          stops: routes,
          now: () => now,
        ).execute(
          Customer(
            id: 'c-new',
            name: 'Almacén Sur',
            addresses: [CustomerAddress(id: 'a-new', street: 'Belgrano 1200')],
            preferences: [
              CustomerPreference(
                id: 'pref-typed',
                dayOfWeek: 1,
                timeWindowStart: '09:00',
              ),
            ],
          ),
        );
    return result.stopId!;
  }

  List<Json> sent(String key, [int push = 0]) => [
    for (final r in pushBodies[push][key] as List)
      Map<String, dynamic>.from(r as Map),
  ];

  Json rejected(Json record, String error, String code) => {
    'uuid': record['uuid'],
    'status': 'rejected',
    'server_id': null,
    'error': error,
    'code': code,
  };

  test('one push carries the customer, its preference, the new stop with '
      'the route and customer uuid, and the route order with the stop in '
      'place by its uuid', () async {
    final stopId = await signUpForToday();

    await engine.push();

    expect(pushBodies, hasLength(1));
    expect(sent('customers').single['uuid'], 'c-new');
    expect(sent('customer_preferences').single['uuid'], 'pref-typed');
    expect(sent('customer_preferences').single['customer_uuid'], 'c-new');
    expect(sent('route_stops'), [
      {
        'uuid': stopId,
        'route_id': 7,
        'customer_uuid': 'c-new',
        'scheduled_time': '10:30',
      },
    ]);
    final order = sent('route_stop_orders').single;
    expect(order['route_id'], 7);
    expect(order['apply_to_template'], false);
    expect(order['stops'], [
      {'id': 71},
      {'id': 72},
      {'id': 73},
      {'id': 74},
      {'uuid': stopId},
      {'id': 75},
    ]);

    final stop = await (db.select(
      db.routeStopTable,
    )..where((t) => t.routeStopId.equals(stopId))).getSingle();
    expect(stop.serverId, isNotNull);
    expect(await queue.countPending(), 0);
  });

  test('a stop of a customer the server knows goes by customer_id', () async {
    final stopId = await driftTransactionRunner(db)(
      () => routes.addNewCustomerStop('c-old', now),
    );

    await engine.push();

    expect(sent('route_stops'), [
      {
        'uuid': stopId,
        'route_id': 7,
        'customer_id': 10,
        'scheduled_time': '10:30',
      },
    ]);
  });

  test(
    'a new stop of a route the server lost is refused on the device',
    () async {
      final stopId = await driftTransactionRunner(db)(
        () => routes.addNewCustomerStop('c-old', now),
      );
      await (db.update(db.routeTable)..where((t) => t.routeId.equals('r-1')))
          .write(const RouteTableCompanion(serverId: drift.Value(null)));

      await engine.push();

      final refused = await queue.getRejected();
      expect(
        refused.firstWhere((c) => c.entityId == stopId).rejectionReason,
        RouteStopPusher.routeNotOnServer,
      );
    },
  );

  test('a new customer stop without a time is still refused on the device '
      'with noTime (S4, L4)', () async {
    final stopId = (await driftTransactionRunner(db)(
      () => routes.addNewCustomerStop('c-old', now),
    ))!;
    await (db.update(db.routeStopTable)
          ..where((t) => t.routeStopId.equals(stopId)))
        .write(const RouteStopTableCompanion(scheduledTime: drift.Value(null)));

    await engine.push();

    final routeStops = pushBodies.isEmpty
        ? const []
        : (pushBodies.first['route_stops'] as List? ?? const []);
    expect(routeStops, isEmpty);
    final refused = await queue.getRejected();
    expect(
      refused.firstWhere((c) => c.entityId == stopId).rejectionReason,
      RouteStopPusher.noTime,
    );
  });

  Future<RouteStopTableData> stopRow(String id) => (db.select(
    db.routeStopTable,
  )..where((t) => t.routeStopId.equals(id))).getSingle();

  group('a new stop the server rejects shows its reason like other '
      'rejected records and leaves the route (T8 A1)', () {
    for (final (code, error) in [
      ('route_not_today', 'La ruta no es tu ruta despachada de hoy.'),
      ('customer_not_found', 'El cliente referido no existe.'),
      ('customer_not_yours', 'El cliente no es tuyo.'),
      ('customer_disabled', 'El cliente está deshabilitado.'),
      (
        'customer_without_address',
        'El cliente no tiene una dirección principal.',
      ),
      ('stop_exists', 'El cliente ya tiene una parada en la ruta.'),
    ]) {
      test(code, () async {
        final stopId = await signUpForToday();
        answer = (entity, record) =>
            entity == 'route_stops' ? rejected(record, error, code) : null;

        await engine.push();

        final refused = await queue.getRejected();
        expect(
          [for (final c in refused) (c.entity, c.entityId, c.rejectionReason)],
          [(PendingEntity.routeStop, stopId, error)],
        );
        expect((await engine.status()).rejectedCount, 1);
        // The customer and its preference were accepted on their own.
        final customer = await (db.select(
          db.customerTable,
        )..where((t) => t.customerId.equals('c-new'))).getSingle();
        expect(customer.serverId, isNotNull);
        // With nothing recorded in it, the stop is disabled on the device
        // and leaves today's route.
        final stop = await stopRow(stopId);
        expect(stop.serverId, isNull);
        expect(stop.enabled, isFalse);
        final listed = await routes.watchDayStops().first;
        expect([for (final s in listed) s.id], isNot(contains(stopId)));
      });
    }
  });

  test('a route order unanswered with the rejected stop is sent again '
      'without it', () async {
    final stopId = await signUpForToday();
    answer = (entity, record) => switch (entity) {
      'route_stops' => rejected(
        record,
        'El cliente ya tiene una parada en la ruta.',
        'stop_exists',
      ),
      // No answer: the order stays pending for the next push.
      'route_stop_orders' => {'uuid': 'unrelated'},
      _ => null,
    };

    await engine.push();
    expect(
      sent('route_stop_orders').single['stops'],
      contains(equals({'uuid': stopId})),
    );

    answer = null;
    await engine.push();

    expect(pushBodies, hasLength(2));
    expect(pushBodies[1].containsKey('route_stops'), isFalse);
    expect(sent('route_stop_orders', 1).single['stops'], [
      {'id': 71},
      {'id': 72},
      {'id': 73},
      {'id': 74},
      {'id': 75},
    ]);
  });

  test('a later reorder does not list the rejected stop', () async {
    final stopId = await signUpForToday();
    answer = (entity, record) => entity == 'route_stops'
        ? rejected(record, 'El cliente no es tuyo.', 'customer_not_yours')
        : null;
    await engine.push();

    answer = null;
    await routes.reorderDayStops(['s-5']);
    await engine.push();

    final stops = sent('route_stop_orders', 1).single['stops'] as List;
    expect(stops, isNot(contains(equals({'uuid': stopId}))));
    expect(stops, contains(equals({'id': 75})));
  });

  group('a rejected new stop with something recorded in it stays on the '
      'route', () {
    test('a payment taken at the stop', () async {
      final stopId = await signUpForToday();
      await db
          .into(db.paymentTable)
          .insert(
            PaymentTableCompanion.insert(
              paymentId: const drift.Value('pay-1'),
              customerId: 'c-new',
              amount: 450,
              paymentMethod: 'EFECTIVO',
              visitId: drift.Value(stopId),
            ),
          );
      answer = (entity, record) => entity == 'route_stops'
          ? rejected(record, 'El cliente no es tuyo.', 'customer_not_yours')
          : null;

      await engine.push();

      final refused = await queue.getRejected();
      expect(refused.map((c) => c.entityId), contains(stopId));
      expect((await stopRow(stopId)).enabled, isTrue);
    });

    test('a recorded visit', () async {
      final stopId = await signUpForToday();
      await db
          .into(db.visitTable)
          .insert(
            VisitTableCompanion.insert(
              visitId: const drift.Value('v-1'),
              routeStopId: stopId,
              customerId: 'c-new',
              visitType: 'delivery',
              arrived_at: now,
            ),
          );
      answer = (entity, record) => entity == 'route_stops'
          ? rejected(record, 'El cliente no es tuyo.', 'customer_not_yours')
          : null;

      await engine.push();

      expect((await stopRow(stopId)).enabled, isTrue);
    });
  });

  test('a rescheduled stop keeps its shape and shows a stop_not_found '
      'rejection', () async {
    final stopId = await routes.rescheduleStop(
      's-5',
      DateTime(2026, 12, 2, 15),
    );
    const error = 'La parada reprogramada referida no existe.';
    answer = (entity, record) => entity == 'route_stops'
        ? rejected(record, error, 'stop_not_found')
        : null;

    await engine.push();

    expect(sent('route_stops'), [
      {'uuid': stopId, 'rescheduled_from_id': 75, 'scheduled_time': '15:00'},
    ]);
    final refused = await queue.getRejected();
    expect(refused.single.entityId, stopId);
    expect(refused.single.rejectionReason, error);
    // A rejected reschedule is not rolled back: the stop stays.
    expect((await stopRow(stopId)).enabled, isTrue);
  });
}
