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
import 'package:app/features/visits/presentation/widgets/previous_visit_section.dart';
import 'package:app/features/sync/pull/pull_applier.dart' show dateOnly;

import '../../../history/data/fake_customer_history_remote.dart';

/// Lets the in-memory database answer; its queries run outside fake time.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  late AppDatabase db;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day, 9);
  final earlier = today.subtract(const Duration(days: 3));

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    for (final (id, name) in [('cust-1', 'Sanatorio'), ('cust-2', 'Nuevo')]) {
      await db
          .into(db.customerTable)
          .insert(
            CustomerTableCompanion.insert(
              customerId: drift.Value(id),
              name: name,
              serverId: const drift.Value(10),
            ),
          );
    }
    await db
        .into(db.productTable)
        .insert(
          ProductTableCompanion.insert(
            productId: const drift.Value('p-1'),
            name: 'Bidón 20L',
            price: 5200,
          ),
        );
    await db
        .into(db.visitOutcomeTable)
        .insert(
          VisitOutcomeTableCompanion.insert(
            id: const drift.Value(2),
            code: const drift.Value('absent'),
            name: 'Ausente',
          ),
        );
    for (final (routeId, day) in [('r-old', earlier), ('r-today', today)]) {
      await db
          .into(db.routeTable)
          .insert(
            RouteTableCompanion.insert(
              routeId: drift.Value(routeId),
              route_date: dateOnly(day),
            ),
          );
    }
    // The earlier stop, where the customer was absent.
    await db
        .into(db.routeStopTable)
        .insert(
          RouteStopTableCompanion.insert(
            routeStopId: const drift.Value('stop-old'),
            routeId: 'r-old',
            customerId: 'cust-1',
            sequence: 1,
            scheduledAt: earlier,
            status: const drift.Value('absent'),
          ),
        );
    await db
        .into(db.visitTable)
        .insert(
          VisitTableCompanion.insert(
            visitId: const drift.Value('visit-old'),
            routeStopId: 'stop-old',
            customerId: 'cust-1',
            visitType: 'visit',
            outcomeId: const drift.Value(2),
            arrived_at: earlier,
          ),
        );
    // Today's open stop, with a sale already made in it.
    await db
        .into(db.routeStopTable)
        .insert(
          RouteStopTableCompanion.insert(
            routeStopId: const drift.Value('stop-today'),
            routeId: 'r-today',
            customerId: 'cust-1',
            sequence: 1,
            scheduledAt: today,
          ),
        );
    await db
        .into(db.saleTable)
        .insert(
          SaleTableCompanion.insert(
            saleId: const drift.Value('sale-today'),
            customerId: 'cust-1',
            totalAmount: 10400,
            paymentMethod: 'cash',
            quantity: 2,
            shipping_amount: 0,
            saleDate: drift.Value(today.add(const Duration(minutes: 5))),
            visitId: const drift.Value('stop-today'),
          ),
        );
    await db
        .into(db.saleItemTable)
        .insert(
          SaleItemTableCompanion.insert(
            saleId: 'sale-today',
            productId: 'p-1',
            quantity: 2,
            unitPrice: 5200,
            subtotal: 10400,
          ),
        );
  });
  tearDown(() => db.close());

  Future<void> pumpProfile(WidgetTester tester, String customerId) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          // A server without more history: the device's records stand.
          customerHistoryRemoteProvider.overrideWithValue(
            FakeCustomerHistoryRemote.alwaysEmpty(),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: CustomerProfileScreen(customerId: customerId),
        ),
      ),
    );
    await settle(tester);
  }

  // Drift schedules a zero-duration timer when a watched query is cancelled.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  Future<void> openVisitTab(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('profile-tab-visit')));
    await settle(tester);
  }

  testWidgets('the last visit is not under the name: it lives in the Visita '
      'tab, right after Historial', (tester) async {
    await pumpProfile(tester, 'cust-1');

    expect(find.text('Última visita'), findsNothing);
    final history = tester.getTopLeft(
      find.byKey(const ValueKey('profile-tab-history')),
    );
    final visit = tester.getTopLeft(
      find.byKey(const ValueKey('profile-tab-visit')),
    );
    final preferences = tester.getTopLeft(
      find.byKey(const ValueKey('profile-tab-preferences')),
    );
    expect(visit.dx, greaterThan(history.dx));
    expect(visit.dx, lessThan(preferences.dx));
    await unmount(tester);
  });

  testWidgets(
    'the Visita tab shows the previous visit, leaving out today\'s open stop',
    (tester) async {
      await pumpProfile(tester, 'cust-1');
      await openVisitTab(tester);

      // The rich view of the visit screen, expanded (S10).
      expect(find.byType(PreviousVisitSection), findsOneWidget);
      expect(
        find.textContaining('${earlier.day}/${earlier.month} · hace 3 días'),
        findsOneWidget,
      );
      expect(find.text('Ausente'), findsOneWidget);
      expect(find.text('Sin ventas, cobros ni devoluciones.'), findsOneWidget);
      // Today's sale belongs to the open stop, not to the previous visit.
      expect(find.text('Venta'), findsNothing);
      await unmount(tester);
    },
  );

  testWidgets('a customer never visited says so in the Visita tab', (
    tester,
  ) async {
    await pumpProfile(tester, 'cust-2');
    await openVisitTab(tester);

    expect(find.text('Sin visitas anteriores registradas.'), findsOneWidget);
    await unmount(tester);
  });
}
