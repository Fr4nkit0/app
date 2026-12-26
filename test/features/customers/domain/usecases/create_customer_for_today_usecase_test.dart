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
import 'package:app/features/route/data/repositories/new_customer_stop.repository.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/domain/usecases/visit_now.usecase.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';

/// field-test-4 S7 (L10, L11): a customer signed up from the route and
/// visited today joins today's route right after the stop being attended.
void main() {
  late AppDatabase db;
  late DriftRouteRepository routes;

  // Wednesday: preferences count it as 3 (0 is Sunday).
  final now = DateTime(2026, 12, 2, 10, 30);
  const today = '2026-12-02';

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    routes = DriftRouteRepository(db, now: () => now);
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-old'),
            name: 'Kiosco Norte',
            serverId: const drift.Value(10),
          ),
        );
  });
  tearDown(() => db.close());

  Future<void> addRoute({int? serverId = 7, String date = today}) => db
      .into(db.routeTable)
      .insert(
        RouteTableCompanion.insert(
          routeId: const drift.Value('r-1'),
          route_date: date,
          serverId: drift.Value(serverId),
        ),
      );

  /// Stops s-1 … s-[count] in route order; [closedAt] closes a stop at
  /// that minute of the morning.
  Future<void> addStops(int count, {Map<int, int> closedAt = const {}}) async {
    for (var i = 1; i <= count; i++) {
      final closed = closedAt[i];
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
              status: drift.Value(closed == null ? 'pending' : 'done'),
              visitedAt: drift.Value(
                closed == null ? null : DateTime(2026, 12, 2, 9, closed),
              ),
            ),
          );
    }
  }

  CreateCustomerForTodayUseCase useCase() => CreateCustomerForTodayUseCase(
    createCustomer: CreateCustomerUseCase(
      customerRepository: DriftCustomerRepository(db),
      transaction: driftTransactionRunner(db),
      now: () => now,
    ),
    stops: routes,
    now: () => now,
  );

  Customer newCustomer({bool withPreference = true}) => Customer(
    id: 'c-new',
    name: 'Almacén Sur',
    addresses: [CustomerAddress(id: 'a-new', street: 'Belgrano 1200')],
    // The typed preference is kept as typed.
    preferences: [
      if (withPreference)
        CustomerPreference(
          id: 'pref-typed',
          dayOfWeek: 1,
          timeWindowStart: '09:00',
          timeWindowEnd: '18:00',
        ),
    ],
  );

  Future<Map<String, int?>> routeNumbers() async {
    final stops = await routes.watchDayStops().first;
    return {for (final RouteStop s in stops) s.id: s.routeNumber};
  }

  Future<List<PendingChangeTableData>> queued(PendingEntity entity) =>
      (db.select(db.pendingChangeTable)
            ..where((t) => t.entity.equals(entity.wireName))
            ..orderBy([(t) => drift.OrderingTerm.asc(t.pendingChangeId)]))
          .get();

  test('with stop 4 the last visited, the new customer gets route number 5 '
      'and the stops from 5 on move one place down', () async {
    await addRoute();
    await addStops(6, closedAt: {1: 1, 2: 2, 3: 3, 4: 4});

    final result = await useCase().execute(newCustomer());

    final stopId = result.stopId!;
    expect(await routeNumbers(), {
      's-1': 1,
      's-2': 2,
      's-3': 3,
      's-4': 4,
      stopId: 5,
      's-5': 6,
      's-6': 7,
    });
    final stops = await routes.watchDayStops().first;
    final created = stops.firstWhere((s) => s.id == stopId);
    expect(created.status, StopStatus.pending);
    expect(created.customer.id, 'c-new');
    // The next stop to visit is the new customer.
    expect(stops.firstWhere((s) => s.status == StopStatus.pending).id, stopId);

    final row = await (db.select(
      db.routeStopTable,
    )..where((t) => t.routeStopId.equals(stopId))).getSingle();
    expect(row.scheduledTime, '10:30:00');
    expect(row.rescheduledFromStopId, isNull);
    expect(row.customerAddressId, 'a-new');

    final preferences = await (db.select(
      db.customerPreferenceTable,
    )..where((t) => t.customerId.equals('c-new'))).get();
    expect(
      [
        for (final p in preferences)
          (p.dayOfWeek, p.timeWindowStart, p.timeWindowEnd),
      ],
      // The typed preference, no window from the sign-up time.
      [(1, '09:00', '18:00')],
    );

    // The stop and the whole route in its new order are queued once.
    final stopChanges = await queued(PendingEntity.routeStop);
    expect(stopChanges.single.entityId, stopId);
    expect(stopChanges.single.action, PendingAction.insert.wireName);
    final order = await queued(PendingEntity.routeStopOrder);
    expect(order.single.entityId, 'r-1');
    expect(order.single.payload, contains('"applyToTemplate":false'));
    expect(
      order.single.payload,
      contains('"stops":["s-1","s-2","s-3","s-4","$stopId","s-5","s-6"]'),
    );
  });

  test(
    'attending stop 4 (a payment taken, the visit not closed yet), the '
    'new customer gets route number 5 and stop 5 becomes 6 (T8 A2)',
    () async {
      await addRoute();
      await addStops(6, closedAt: {1: 1, 2: 2, 3: 3});
      await db
          .into(db.paymentTable)
          .insert(
            PaymentTableCompanion.insert(
              paymentId: const drift.Value('pay-4'),
              customerId: 'c-old',
              amount: 450,
              paymentMethod: 'EFECTIVO',
              visitId: const drift.Value('s-4'),
            ),
          );

      final result = await useCase().execute(newCustomer());

      expect(await routeNumbers(), {
        's-1': 1,
        's-2': 2,
        's-3': 3,
        's-4': 4,
        result.stopId!: 5,
        's-5': 6,
        's-6': 7,
      });
    },
  );

  test('visits out of route order: the new stop follows the stop visited '
      'last and pending stops keep the numbers left', () async {
    await addRoute();
    // Stop 3 was visited after stop 1, skipping 2.
    await addStops(5, closedAt: {1: 1, 3: 5});

    final result = await useCase().execute(newCustomer());

    expect(await routeNumbers(), {
      's-1': 1,
      's-2': 2,
      's-3': 3,
      result.stopId!: 4,
      's-4': 5,
      's-5': 6,
    });
  });

  test(
    'with no stop visited yet the new stop is the first pending one',
    () async {
      await addRoute();
      await addStops(3);

      final result = await useCase().execute(newCustomer());

      expect(await routeNumbers(), {
        result.stopId!: 1,
        's-1': 2,
        's-2': 3,
        's-3': 4,
      });
    },
  );

  group('without a route of today on the server', () {
    Future<void> expectOnlyCustomer(CustomerForToday result) async {
      expect(result.stopId, isNull);
      expect(result.customer.id, 'c-new');
      final stops = await (db.select(
        db.routeStopTable,
      )..where((t) => t.customerId.equals('c-new'))).get();
      expect(stops, isEmpty);
      expect(await queued(PendingEntity.routeStop), isEmpty);
      expect(await queued(PendingEntity.routeStopOrder), isEmpty);
      expect((await queued(PendingEntity.customer)).single.entityId, 'c-new');
      final preference = (await queued(
        PendingEntity.customerPreference,
      )).single;
      expect(preference.entityId, 'pref-typed');
      expect(await routes.hasTodayRoute(), isFalse);
    }

    test(
      'no route today: only the customer and its typed preference',
      () async {
        // Yesterday's route does not count.
        await addRoute(date: '2026-12-01');
        await addStops(2, closedAt: {1: 1});

        await expectOnlyCustomer(await useCase().execute(newCustomer()));
      },
    );

    test('a route of today the server does not have yet', () async {
      await addRoute(serverId: null);
      await addStops(2, closedAt: {1: 1});

      await expectOnlyCustomer(await useCase().execute(newCustomer()));
    });
  });

  test('a route of today on the server can take the new stop', () async {
    await addRoute();
    expect(await routes.hasTodayRoute(), isTrue);
  });

  test('the typed preference is stored as typed, with no preference for '
      'today added', () async {
    await addRoute();

    await useCase().execute(newCustomer());

    final stored = await (db.select(
      db.customerPreferenceTable,
    )..where((t) => t.customerId.equals('c-new'))).get();
    expect(
      [
        for (final p in stored)
          (p.dayOfWeek, p.timeWindowStart, p.timeWindowEnd),
      ],
      [(1, '09:00', '18:00')],
    );
  });

  // field-test-8 S2: a customer signed up for today without a weekly
  // preference gets one for today's weekday, so it lands in that folder.
  test('without a typed preference the customer joins today\'s route and '
      'gets an enabled preference for today\'s weekday with no window, '
      'queued after the customer', () async {
    await addRoute();
    await addStops(2, closedAt: {1: 1});

    final result = await useCase().execute(newCustomer(withPreference: false));

    expect(result.stopId, isNotNull);
    final stored = await (db.select(
      db.customerPreferenceTable,
    )..where((t) => t.customerId.equals('c-new'))).get();
    expect(
      [
        for (final p in stored)
          (p.dayOfWeek, p.timeWindowStart, p.timeWindowEnd, p.enabled),
      ],
      // Wednesday is 3 (0 is Sunday); '00:00' with no end is no window.
      [(3, '00:00', null, true)],
    );
    expect(
      [for (final p in result.customer.preferences) p.id],
      [stored.single.customerPreferenceId],
    );
    final preference = (await queued(PendingEntity.customerPreference)).single;
    expect(preference.entityId, stored.single.customerPreferenceId);
    expect(preference.action, PendingAction.insert.wireName);
    final customer = (await queued(PendingEntity.customer)).single;
    expect(customer.entityId, 'c-new');
    // The customer travels before its preference.
    expect(customer.pendingChangeId, lessThan(preference.pendingChangeId));
    expect((await queued(PendingEntity.routeStop)), hasLength(1));
  });

  test('without a route of today the preference for today is still '
      'stored', () async {
    await useCase().execute(newCustomer(withPreference: false));

    final stored = await (db.select(
      db.customerPreferenceTable,
    )..where((t) => t.customerId.equals('c-new'))).get();
    expect([for (final p in stored) p.dayOfWeek], [3]);
    expect(await queued(PendingEntity.customerPreference), hasLength(1));
  });

  test('on a Sunday the preference is for day 0, as the server numbers '
      'it', () async {
    final sunday = DateTime(2026, 12, 6, 10, 30);
    await CreateCustomerForTodayUseCase(
      createCustomer: CreateCustomerUseCase(
        customerRepository: DriftCustomerRepository(db),
        transaction: driftTransactionRunner(db),
        now: () => sunday,
      ),
      stops: DriftRouteRepository(db, now: () => sunday),
      now: () => sunday,
    ).execute(newCustomer(withPreference: false));

    final stored = await (db.select(
      db.customerPreferenceTable,
    )..where((t) => t.customerId.equals('c-new'))).get();
    expect([for (final p in stored) p.dayOfWeek], [0]);
  });

  test('a failing stop leaves no preference for today behind', () async {
    await addRoute();
    final failing = CreateCustomerForTodayUseCase(
      createCustomer: CreateCustomerUseCase(
        customerRepository: DriftCustomerRepository(db),
        transaction: driftTransactionRunner(db),
        now: () => now,
      ),
      stops: _FailingStops(),
      now: () => now,
    );

    await expectLater(
      failing.execute(newCustomer(withPreference: false)),
      throwsA(anything),
    );

    expect(await db.select(db.customerPreferenceTable).get(), isEmpty);
    expect(await queued(PendingEntity.customerPreference), isEmpty);
  });

  test('Sumar parada of an existing customer adds its stop of today and no '
      'preference (folders-and-truck-tab S5)', () async {
    await addRoute();
    await addStops(2, closedAt: {1: 1});
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-natalia'),
            name: 'Natalia',
            serverId: const drift.Value(11),
          ),
        );

    final result = await VisitNowUseCase(
      stops: routes,
      transaction: driftTransactionRunner(db),
      now: () => now,
    ).execute('c-natalia');

    expect(result, isA<VisitNowAddedStop>());
    expect(await db.select(db.customerPreferenceTable).get(), isEmpty);
    expect(await queued(PendingEntity.customerPreference), isEmpty);
  });

  test('a failing stop leaves nothing behind: one unit of work', () async {
    await addRoute();
    await addStops(2, closedAt: {1: 1});
    final failing = CreateCustomerForTodayUseCase(
      createCustomer: CreateCustomerUseCase(
        customerRepository: DriftCustomerRepository(db),
        transaction: driftTransactionRunner(db),
        now: () => now,
      ),
      stops: _FailingStops(),
      now: () => now,
    );

    await expectLater(failing.execute(newCustomer()), throwsA(anything));

    final customers = await (db.select(
      db.customerTable,
    )..where((t) => t.customerId.equals('c-new'))).get();
    expect(customers, isEmpty);
    expect(await queued(PendingEntity.customer), isEmpty);
  });
}

/// Fails after the customer was written in the same unit of work.
class _FailingStops implements NewCustomerStopRepository {
  @override
  Future<bool> hasTodayRoute() async => true;

  @override
  Future<String?> todayStopIdOf(String customerId) async => null;

  @override
  Future<String?> addNewCustomerStop(String customerId, DateTime at) =>
      throw Exception('disk full');
}
