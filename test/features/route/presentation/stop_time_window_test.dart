import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/route/data/repositories/drift_route_repository.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/domain/models/stop_time_window.dart';
import 'package:app/features/route/presentation/widgets/next_stop_card.dart';
import 'package:app/features/route/presentation/widgets/reorder_stop_tile.dart';
import 'package:app/features/route/presentation/widgets/route_stop_card.dart';

import '../../../support/seed_customers.dart';

RouteStop _stop({StopTimeWindow? window, bool hasScheduledTime = true}) =>
    RouteStop(
      id: 's-1',
      customer: Customer(
        id: 'c-1',
        name: 'Kiosco Norte',
        addresses: const [],
        preferences: const [],
      ),
      status: StopStatus.pending,
      scheduledAt: DateTime(2026, 10, 28, 8, 15),
      hasScheduledTime: hasScheduledTime,
      timeWindow: window,
    );

const _window = StopTimeWindow(start: '08:15', end: '10:30');

Widget _host(Widget child) => ProviderScope(
  child: MaterialApp(
    theme: AppTheme.lightTheme,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

void main() {
  group('route stop card (S7)', () {
    testWidgets('shows the customer window instead of the time', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          RouteStopCard(
            stop: _stop(window: _window),
            onTap: () {},
          ),
        ),
      );

      expect(find.text('08:15 – 10:30'), findsOneWidget);
      expect(find.text('08:15'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('without a window it keeps the single time', (tester) async {
      await tester.pumpWidget(
        _host(RouteStopCard(stop: _stop(), onTap: () {})),
      );

      expect(find.text('08:15'), findsOneWidget);
    });

    testWidgets('a stop without a time but with a window shows the window', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          RouteStopCard(
            stop: _stop(window: _window, hasScheduledTime: false),
            onTap: () {},
          ),
        ),
      );

      expect(find.text('08:15 – 10:30'), findsOneWidget);
    });

    testWidgets('fits a 320dp screen without overflow', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _host(
          RouteStopCard(
            stop: _stop(window: _window),
            onTap: () {},
            isNext: true,
          ),
        ),
      );

      expect(tester.takeException(), isNull);
    });
  });

  group('next stop card (S7)', () {
    Widget card(RouteStop stop) =>
        _host(NextStopCard(stop: stop, custodyCount: 0, onTap: () {}));

    testWidgets('shows the customer window', (tester) async {
      await tester.pumpWidget(card(_stop(window: _window)));

      expect(find.text('Programada 08:15 – 10:30'), findsOneWidget);
    });

    testWidgets('without a window it keeps the single time', (tester) async {
      await tester.pumpWidget(card(_stop()));

      expect(find.text('Programada 08:15'), findsOneWidget);
    });
  });

  group('reorder stop tile (S7)', () {
    Widget tile(RouteStop stop) => MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: ReorderableListView(
          onReorder: (_, _) {},
          buildDefaultDragHandles: false,
          children: [
            ReorderStopTile(key: const ValueKey('s-1'), stop: stop, index: 0),
          ],
        ),
      ),
    );

    testWidgets('shows the customer window', (tester) async {
      await tester.pumpWidget(tile(_stop(window: _window)));

      expect(find.text('08:15 – 10:30 hs'), findsOneWidget);
    });

    testWidgets('without a window it keeps the single time', (tester) async {
      await tester.pumpWidget(tile(_stop()));

      expect(find.text('08:15 hs'), findsOneWidget);
    });
  });

  testWidgets('a stop read from the database shows the window the customer '
      'prefers that weekday', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    try {
      final stops = await tester.runAsync(() async {
        await seedTestCustomers(db);
        await db
            .into(db.routeTable)
            .insert(
              RouteTableCompanion.insert(
                routeId: const drift.Value('route-wed'),
                route_date: '2026-10-28',
              ),
            );
        await db
            .into(db.routeStopTable)
            .insert(
              RouteStopTableCompanion.insert(
                routeStopId: const drift.Value('stop-3'),
                routeId: 'route-wed',
                customerId: 'mock-customer-3',
                sequence: 1,
                scheduledAt: DateTime(2026, 10, 28, 8, 15),
                scheduledTime: const drift.Value('08:15:00'),
              ),
            );
        // Wednesday: the seeded mock-customer-3 prefers 09:00–13:00.
        return DriftRouteRepository(
          db,
          now: () => DateTime(2026, 10, 28, 7),
        ).watchDayStops().first;
      });

      await tester.pumpWidget(
        _host(RouteStopCard(stop: stops!.single, onTap: () {})),
      );

      expect(find.text('09:00 – 13:00'), findsOneWidget);
      expect(find.text('08:15'), findsNothing);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(db.close);
    }
  });
}
