import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/presentation/screens/customer_list_screen.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';

/// Lets the in-memory database answer; its queries run outside fake time.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}

String _today() {
  final d = DateTime.now();
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    for (final (id, name) in [
      ('cust-1', 'Kiosco Norte'),
      ('cust-2', 'Almacén Sur'),
    ]) {
      await db
          .into(db.customerTable)
          .insert(
            CustomerTableCompanion.insert(
              customerId: drift.Value(id),
              name: name,
            ),
          );
    }
  });
  tearDown(() => db.close());

  Future<void> openProfileFromList(
    WidgetTester tester, {
    Stream<List<CustomerRental>>? rentals,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          if (rentals != null)
            customerActiveRentalsProvider(
              'cust-1',
            ).overrideWith((_) => rentals),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(body: CustomerListScreen()),
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.text('Kiosco Norte'));
    await settle(tester);
    expect(find.text('Perfil de Cliente'), findsOneWidget);

    await tester.tap(find.byTooltip('Dar de baja'));
    await settle(tester);
  }

  Future<CustomerTableData> customer() => (db.select(
    db.customerTable,
  )..where((t) => t.customerId.equals('cust-1'))).getSingle();

  Future<void> dispose(WidgetTester tester) async {
    // Drift schedules a zero-duration timer when a watched query is cancelled.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  testWidgets(
    'confirming the disable returns to the list without the customer',
    (tester) async {
      await openProfileFromList(tester);

      expect(find.text('¿Dar de baja a Kiosco Norte?'), findsOneWidget);
      expect(
        find.textContaining('Solo la oficina puede volver a darlo de alta'),
        findsOneWidget,
      );
      expect(find.textContaining('ruta de hoy'), findsNothing);

      await tester.tap(find.widgetWithText(FilledButton, 'Dar de baja'));
      await settle(tester);

      expect((await tester.runAsync(customer))!.enabled, isFalse);
      final queued = await tester.runAsync(
        () => db.select(db.pendingChangeTable).get(),
      );
      expect(queued, hasLength(1));

      // Back on the list, which no longer shows the customer.
      expect(find.text('Perfil de Cliente'), findsNothing);
      expect(find.text('Kiosco Norte'), findsNothing);
      expect(find.text('Almacén Sur'), findsOneWidget);

      await dispose(tester);
    },
  );

  testWidgets('cancelling the dialog changes nothing', (tester) async {
    await openProfileFromList(tester);

    await tester.tap(find.text('Cancelar'));
    await settle(tester);

    expect((await tester.runAsync(customer))!.enabled, isTrue);
    expect(
      await tester.runAsync(() => db.select(db.pendingChangeTable).get()),
      isEmpty,
    );
    expect(find.text('Perfil de Cliente'), findsOneWidget);

    await dispose(tester);
  });

  const rentalWarning =
      'Tiene un alquiler activo: la baja no lo cierra. Retirá el equipo aparte.';

  Future<void> giveActiveRental({bool enabled = true}) async {
    await db
        .into(db.productTable)
        .insert(
          ProductTableCompanion.insert(
            productId: const drift.Value('p-disp'),
            name: 'Dispenser frío/calor',
            price: 5000,
          ),
        );
    await db
        .into(db.customerRentalTable)
        .insert(
          CustomerRentalTableCompanion.insert(
            rentalId: const drift.Value('rent-1'),
            customerId: 'cust-1',
            productId: 'p-disp',
            enabled: drift.Value(enabled),
          ),
        );
  }

  Future<CustomerRentalTableData> rental() => (db.select(
    db.customerRentalTable,
  )..where((t) => t.rentalId.equals('rent-1'))).getSingle();

  testWidgets('S9 a customer with an active rental is warned the disable does '
      'not end it, and the rental stays active', (tester) async {
    await giveActiveRental();

    await openProfileFromList(tester);

    expect(find.textContaining(rentalWarning), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Dar de baja'));
    await settle(tester);

    expect((await tester.runAsync(customer))!.enabled, isFalse);
    expect((await tester.runAsync(rental))!.enabled, isTrue);

    await dispose(tester);
  });

  testWidgets('S9 no rental warning without an active rental', (tester) async {
    await giveActiveRental(enabled: false);

    await openProfileFromList(tester);

    expect(find.text('¿Dar de baja a Kiosco Norte?'), findsOneWidget);
    expect(find.textContaining('alquiler activo'), findsNothing);

    await tester.tap(find.text('Cancelar'));
    await settle(tester);
    await dispose(tester);
  });

  testWidgets('S9 while the active rentals are still loading the disable '
      'waits for them and still warns', (tester) async {
    final rentals = StreamController<List<CustomerRental>>();
    addTearDown(rentals.close);

    await openProfileFromList(tester, rentals: rentals.stream);
    expect(find.text('¿Dar de baja a Kiosco Norte?'), findsNothing);

    rentals.add(const [
      CustomerRental(
        id: 'rent-1',
        customerId: 'cust-1',
        productId: 'p-disp',
        productName: 'Dispenser frío/calor',
      ),
    ]);
    await settle(tester);

    expect(find.text('¿Dar de baja a Kiosco Norte?'), findsOneWidget);
    expect(find.textContaining(rentalWarning), findsOneWidget);

    await tester.tap(find.text('Cancelar'));
    await settle(tester);
    await dispose(tester);
  });

  testWidgets('S9 when the active rentals cannot be read the dialog shows '
      'without the warning and the disable goes on', (tester) async {
    await openProfileFromList(
      tester,
      rentals: Stream<List<CustomerRental>>.error(StateError('db')),
    );

    expect(find.text('¿Dar de baja a Kiosco Norte?'), findsOneWidget);
    expect(find.textContaining('alquiler activo'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Dar de baja'));
    await settle(tester);

    expect((await tester.runAsync(customer))!.enabled, isFalse);

    await dispose(tester);
  });

  testWidgets('a customer with a stop today can be disabled and the dialog '
      'says so', (tester) async {
    await db
        .into(db.routeTable)
        .insert(
          RouteTableCompanion.insert(
            routeId: const drift.Value('r-1'),
            route_date: _today(),
          ),
        );
    await db
        .into(db.routeStopTable)
        .insert(
          RouteStopTableCompanion.insert(
            routeStopId: const drift.Value('stop-1'),
            routeId: 'r-1',
            customerId: 'cust-1',
            sequence: 1,
            scheduledAt: DateTime.now(),
          ),
        );

    await openProfileFromList(tester);

    expect(find.textContaining('ruta de hoy'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Dar de baja'));
    await settle(tester);

    expect((await tester.runAsync(customer))!.enabled, isFalse);

    await dispose(tester);
  });

  group('T6 S5 a customer who owes money cannot be disabled (L8)', () {
    Future<void> giveBalance(int balance) => db
        .into(db.customerBalanceTable)
        .insert(
          CustomerBalanceTableCompanion.insert(
            customerId: 'cust-1',
            currentBalance: drift.Value(balance),
          ),
        );

    testWidgets('the reason shows instead of the confirmation and nothing is '
        'disabled nor queued', (tester) async {
      await giveBalance(2500);

      await openProfileFromList(tester);

      expect(
        find.text(
          'No se puede dar de baja: tiene una deuda pendiente de \$2.500. '
          'Cobrala primero.',
        ),
        findsOneWidget,
      );
      expect(find.text('¿Dar de baja a Kiosco Norte?'), findsNothing);
      expect((await tester.runAsync(customer))!.enabled, isTrue);
      expect(
        await tester.runAsync(() => db.select(db.pendingChangeTable).get()),
        isEmpty,
      );
      expect(find.text('Perfil de Cliente'), findsOneWidget);

      await dispose(tester);
    });

    testWidgets('a customer with credit is asked to confirm and is disabled', (
      tester,
    ) async {
      await giveBalance(-400);

      await openProfileFromList(tester);

      expect(find.text('¿Dar de baja a Kiosco Norte?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Dar de baja'));
      await settle(tester);

      expect((await tester.runAsync(customer))!.enabled, isFalse);

      await dispose(tester);
    });
  });
}
