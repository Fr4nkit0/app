import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/route/data/repositories/drift_route_repository.dart';

/// The driver just attended route number 39 and signs up a new customer:
/// the new stop takes number 40 and the old 40 moves to 41, even when an
/// earlier stop still pending carries a record from a visit never closed
/// (field data of 2026-12-04: every new stop went after such a stop).
void main() {
  late AppDatabase db;
  late DriftRouteRepository routes;

  final now = DateTime(2026, 12, 2, 10, 30);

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
        .into(db.routeTable)
        .insert(
          RouteTableCompanion.insert(
            routeId: const drift.Value('r-1'),
            route_date: '2026-12-02',
            serverId: const drift.Value(7),
          ),
        );
    // 50 stops; the server positions have holes where stops the app never
    // receives sit. Stops 1 to 39 visited in order; 40 to 50 pending.
    for (var i = 1; i <= 50; i++) {
      await db
          .into(db.routeStopTable)
          .insert(
            RouteStopTableCompanion.insert(
              routeStopId: drift.Value('s-$i'),
              routeId: 'r-1',
              customerId: 'c-old',
              sequence: i,
              position: drift.Value(i + i ~/ 4),
              scheduledAt: DateTime(2026, 12, 2, 8),
              serverId: drift.Value(1000 + i),
              status: drift.Value(i <= 39 ? 'done' : 'pending'),
              visitedAt: drift.Value(
                i <= 39
                    ? DateTime(2026, 12, 2, 8).add(Duration(minutes: i))
                    : null,
              ),
            ),
          );
    }
  });
  tearDown(() => db.close());

  Future<void> recordPayment(String stopId, DateTime at) => db
      .into(db.paymentTable)
      .insert(
        PaymentTableCompanion.insert(
          customerId: 'c-old',
          amount: 100,
          paymentMethod: 'cash',
          visitId: drift.Value(stopId),
          createdAt: drift.Value(at),
        ),
      );

  // markStop stamps the close with the wall clock, so the tests pin it.
  Future<void> closeAt(String stopId, DateTime at) =>
      (db.update(db.routeStopTable)..where((t) => t.routeStopId.equals(stopId)))
          .write(RouteStopTableCompanion(visitedAt: drift.Value(at)));

  Future<Map<String, int?>> numbers() async {
    final stops = await routes.watchDayStops().first;
    return {for (final s in stops) s.id: s.routeNumber};
  }

  test('the added stop is marked as added by the driver; planned stops and '
      'a same-day reschedule are not (S5)', () async {
    final replacementId = await routes.rescheduleStop(
      's-40',
      DateTime(2026, 12, 2, 15, 5),
    );

    final id = await routes.addNewCustomerStop('c-new', now);

    final stored = await (db.select(
      db.routeStopTable,
    )..where((t) => t.routeStopId.equals(id!))).getSingle();
    expect(stored.addedByDriver, isTrue);
    final marked = {
      for (final s in await routes.watchDayStops().first) s.id: s.addedByDriver,
    };
    expect(marked[id], isTrue);
    expect(marked[replacementId], isFalse);
    expect(marked['s-41'], isFalse);
    expect(marked.values.where((m) => m), hasLength(1));
  });

  test('after closing 39, the new stop is 40', () async {
    final id = await routes.addNewCustomerStop('c-new', now);

    final n = await numbers();
    expect(n['s-39'], 39);
    expect(n[id], 40);
    expect(n['s-40'], 41);
    expect(n['s-50'], 51);
  });

  test('a record left on a pending stop before the last close does not '
      'pull the new stop after it', () async {
    // A payment taken at stop 48 early in the day, its visit never closed.
    await recordPayment('s-48', DateTime(2026, 12, 2, 8, 5));

    final id = await routes.addNewCustomerStop('c-new', now);

    final n = await numbers();
    expect(n['s-39'], 39);
    expect(n[id], 40);
    expect(n['s-40'], 41);
    expect(n['s-48'], 49);
  });

  test('attending 40 with a payment taken after closing 39, the new stop '
      'is 41', () async {
    await recordPayment('s-40', DateTime(2026, 12, 2, 8, 45));

    final id = await routes.addNewCustomerStop('c-new', now);

    final n = await numbers();
    expect(n['s-40'], 40);
    expect(n[id], 41);
    expect(n['s-41'], 42);
  });

  test('after rescheduling 40 to later today, its replacement keeps 40 and '
      'the new stop is 41', () async {
    // Field data of 2026-12-05: the replacement of the stop rescheduled
    // last was pushed after the new stop.
    final replacementId = await routes.rescheduleStop(
      's-40',
      DateTime(2026, 12, 2, 15, 5),
    );
    await closeAt('s-40', now);

    final id = await routes.addNewCustomerStop('c-new', now);

    final n = await numbers();
    expect(n.containsKey('s-40'), isFalse);
    expect(n['s-39'], 39);
    expect(n[replacementId], 40);
    expect(n[id], 41);
    expect(n['s-41'], 42);
  });

  test('an earlier stop rescheduled to later today keeps its number when 39 '
      'is closed last', () async {
    final replacementId = await routes.rescheduleStop(
      's-38',
      DateTime(2026, 12, 2, 15, 5),
    );
    await closeAt('s-38', now);
    await closeAt('s-39', now.add(const Duration(minutes: 1)));

    final id = await routes.addNewCustomerStop('c-new', now);

    final n = await numbers();
    expect(n.containsKey('s-38'), isFalse);
    expect(n[replacementId], 38);
    expect(n['s-39'], 39);
    expect(n[id], 40);
    expect(n['s-40'], 41);
  });
}
