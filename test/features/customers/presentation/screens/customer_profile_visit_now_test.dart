import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/presentation/screens/customer_profile_screen.dart';
import 'package:app/features/history/presentation/providers/customer_history_download_provider.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/visits/presentation/screens/visit_screen.dart';

import '../../../history/data/fake_customer_history_remote.dart';

/// S3: the profile's bottom button visits the customer now. Without a stop
/// today it says "Visitar ahora" and adds one to today's route; with one it
/// says "Ir a su visita" and opens it.
void main() {
  late AppDatabase db;
  final now = DateTime(2026, 12, 2, 10, 30);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    for (final (id, name) in [('cust-1', 'Sanatorio'), ('cust-2', 'Kiosco')]) {
      await db
          .into(db.customerTable)
          .insert(
            CustomerTableCompanion.insert(
              customerId: drift.Value(id),
              name: name,
            ),
          );
    }
    await db
        .into(db.customerAddressTable)
        .insert(
          CustomerAddressTableCompanion.insert(
            addressId: const drift.Value('a-1'),
            customerId: const drift.Value('cust-1'),
            street: const drift.Value('Belgrano 1200'),
            isPrimary: const drift.Value(true),
          ),
        );
  });
  tearDown(() => db.close());

  Future<void> addTodayRoute() => db
      .into(db.routeTable)
      .insert(
        RouteTableCompanion.insert(
          routeId: const drift.Value('r-1'),
          route_date: '2026-12-02',
          serverId: const drift.Value(7),
        ),
      );

  Future<void> addStop(String id, String customerId, {String? status}) => db
      .into(db.routeStopTable)
      .insert(
        RouteStopTableCompanion.insert(
          routeStopId: drift.Value(id),
          routeId: 'r-1',
          customerId: customerId,
          sequence: id == 's-1' ? 1 : 2,
          scheduledAt: DateTime(2026, 12, 2, 8),
          serverId: drift.Value(id == 's-1' ? 71 : 72),
          status: drift.Value(status ?? 'pending'),
        ),
      );

  /// Lets the in-memory database answer; its queries run outside fake time.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> pumpProfile(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    // The test font (Ahem) is wider than the real one: header rows overflow
    // here only.
    final onError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exceptionAsString().contains('RenderFlex overflowed')) {
        return;
      }
      onError?.call(details);
    };
    addTearDown(() => FlutterError.onError = onError);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          customerHistoryRemoteProvider.overrideWithValue(
            FakeCustomerHistoryRemote.alwaysEmpty(),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const CustomerProfileScreen(customerId: 'cust-1'),
        ),
      ),
    );
    await settle(tester);
  }

  // Drift schedules a zero-duration timer when a watched query is cancelled.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  Finder button(String label) => find.widgetWithText(FilledButton, label);

  Future<List<RouteStopTableData>> stopsOf(String customerId) => (db.select(
    db.routeStopTable,
  )..where((t) => t.customerId.equals(customerId))).get();

  testWidgets('without a stop today "Visitar ahora" adds the customer to '
      'today\'s route and opens the new stop\'s visit', (tester) async {
    await addTodayRoute();
    await addStop('s-1', 'cust-2');
    await pumpProfile(tester);

    expect(button('Ir a su visita'), findsNothing);
    expect(button('Visitar ahora').hitTestable(), findsOneWidget);
    await tester.tap(button('Visitar ahora'));
    await settle(tester);

    final added = (await tester.runAsync(() => stopsOf('cust-1')))!;
    expect(added, hasLength(1));
    expect(added.single.status, 'pending');
    final visit = tester.widget<VisitScreen>(find.byType(VisitScreen));
    expect(visit.stopId, added.single.routeStopId);
    final changes = (await tester.runAsync(
      () => db.select(db.pendingChangeTable).get(),
    ))!;
    expect(changes.map((c) => c.entity), [
      PendingEntity.routeStop.wireName,
      PendingEntity.routeStopOrder.wireName,
    ]);

    await unmount(tester);
  });

  for (final status in ['pending', 'done']) {
    testWidgets('with a $status stop today "Ir a su visita" opens it and '
        'adds no stop', (tester) async {
      await addTodayRoute();
      await addStop('s-1', 'cust-2');
      await addStop('s-2', 'cust-1', status: status);
      await pumpProfile(tester);

      expect(button('Visitar ahora'), findsNothing);
      expect(button('Ir a su visita').hitTestable(), findsOneWidget);
      await tester.tap(button('Ir a su visita'));
      await settle(tester);

      final visit = tester.widget<VisitScreen>(find.byType(VisitScreen));
      expect(visit.stopId, 's-2');
      expect((await tester.runAsync(() => stopsOf('cust-1')))!, hasLength(1));
      expect(
        (await tester.runAsync(() => db.select(db.pendingChangeTable).get()))!,
        isEmpty,
      );

      await unmount(tester);
    });
  }

  testWidgets('without a route of today the tap says so and writes '
      'nothing', (tester) async {
    await pumpProfile(tester);

    await tester.tap(button('Visitar ahora'));
    await settle(tester);

    expect(find.text('No tenés una ruta de hoy para sumarlo.'), findsOneWidget);
    expect(find.byType(VisitScreen), findsNothing);
    expect(find.byType(CustomerProfileScreen), findsOneWidget);
    expect((await tester.runAsync(() => stopsOf('cust-1')))!, isEmpty);
    expect(
      (await tester.runAsync(() => db.select(db.pendingChangeTable).get()))!,
      isEmpty,
    );

    await unmount(tester);
  });
}
