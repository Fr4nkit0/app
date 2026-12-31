import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/providers/app_version_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';
import 'package:app/features/expenses/presentation/providers/driver_expense_providers.dart';
import 'package:app/features/expenses/presentation/screens/expenses_screen.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/auth/auth_controller.dart';
import 'package:app/features/inventory/domain/models/truck_skeletons.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/products/presentation/providers/product_list_provider.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/profile/models/truck_rental_stock.dart';
import 'package:app/features/truck/truck_screen.dart';
import 'package:app/features/profile/providers/truck_rental_stock_provider.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/sync/domain/models/sync_status.dart';
import 'package:app/features/sync/presentation/providers/sync_providers.dart';


class _SignedIn extends AuthController {
  @override
  AuthState build() =>
      AuthState(isAuthenticated: true, displayName: 'Esteban Benítez');
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  ProviderContainer makeContainer({
    SyncStatus status = const SyncStatus(),
    List<Product> products = const [],
    TruckSkeletons? skeletons,
    List<TruckRentalStock> rentals = const [],
    bool driverExpenses = false,
    List<DriverExpense> expenses = const [],
  }) {
    final container = ProviderContainer(
      overrides: [
        driverExpensesEnabledProvider.overrideWithValue(driverExpenses),
        todayDriverExpensesProvider.overrideWith(
          (ref) => Stream.value(expenses),
        ),
        productListProvider.overrideWith((ref) => Stream.value(products)),
        truckSkeletonsProvider.overrideWith((ref) => Stream.value(skeletons)),
        truckRentalStockProvider.overrideWith((ref) async => rentals),
        authControllerProvider.overrideWith(_SignedIn.new),
        syncStatusProvider.overrideWith((ref) => Stream.value(status)),
        syncRunningProvider.overrideWith((ref) => Stream.value(false)),
        routeAllStopsProvider.overrideWith(
          (ref) => Stream.value(const <RouteStop>[]),
        ),
        routeDayProvider.overrideWith(
          (ref) => Stream.value(const <RouteStop>[]),
        ),
        appVersionProvider.overrideWith((ref) async => '1.0.0 (1)'),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<ProviderContainer> pumpTruck(
    WidgetTester tester, {
    SyncStatus status = const SyncStatus(),
    List<Product> products = const [],
    TruckSkeletons? skeletons,
    List<TruckRentalStock> rentals = const [],
    bool driverExpenses = false,
    List<DriverExpense> expenses = const [],
  }) async {
    final container = makeContainer(
      status: status,
      products: products,
      skeletons: skeletons,
      rentals: rentals,
      driverExpenses: driverExpenses,
      expenses: expenses,
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const TruckScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('is titled Camión, without a back button', (tester) async {
    await pumpTruck(tester);

    expect(find.text('Camión'), findsOneWidget);
    expect(find.byTooltip('Volver'), findsNothing);
    expect(find.byType(BackButton), findsNothing);
  });

  testWidgets('with the expenses flag on shows the day expenses and opens '
      'them', (tester) async {
    await pumpTruck(
      tester,
      driverExpenses: true,
      expenses: [
        DriverExpense(
          id: 'e-1',
          category: ExpenseCategory.cng,
          amount: 5000,
          spentAt: DateTime(2026, 12, 5, 9),
          origin: ExpenseOrigin.driver,
          status: DriverExpenseStatus.pending,
        ),
        DriverExpense(
          id: 'e-2',
          category: ExpenseCategory.food,
          amount: 700,
          spentAt: DateTime(2026, 12, 5, 9),
          origin: ExpenseOrigin.driver,
          status: DriverExpenseStatus.cancelled,
        ),
      ],
    );

    await tester.scrollUntilVisible(find.text('Ver gastos'), 200);
    expect(find.text('Gastos del día'), findsOneWidget);
    expect(find.text('\$5.000'), findsOneWidget);
    await tester.tap(find.text('Ver gastos'));
    await tester.pumpAndSettle();
    expect(find.byType(ExpensesScreen), findsOneWidget);
  });

  testWidgets('with the expenses flag off there is no expenses entry', (
    tester,
  ) async {
    await pumpTruck(tester);

    expect(find.text('Gastos del día'), findsNothing);
    expect(find.text('Ver gastos'), findsNothing);
  });

  testWidgets('shows what each product has left on the truck', (tester) async {
    await pumpTruck(
      tester,
      products: const [
        Product(
          id: 'p1',
          name: 'Bidón 20L',
          unitLabel: 'Retornable',
          price: 3500,
          available: 12,
        ),
        Product(
          id: 'p2',
          name: 'Soda 2L',
          unitLabel: 'Sifón',
          price: 900,
          available: 0,
        ),
      ],
    );

    final section = find.text('Carga en la camioneta');
    expect(section, findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('truck-load-p1')),
        matching: find.text('Bidón 20L'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('truck-load-p1')),
        matching: find.text('12'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('truck-load-p2')),
        matching: find.text('Soda 2L'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('truck-load-p2')),
        matching: find.text('0'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows the skeletons loaded and left on the truck', (
    tester,
  ) async {
    await pumpTruck(
      tester,
      products: const [
        Product(
          id: 'p1',
          name: 'Bidón 20L',
          unitLabel: 'Retornable',
          price: 3500,
          available: 12,
        ),
      ],
      skeletons: const TruckSkeletons(
        loaded: 6,
        remaining: -1,
        hasActivity: true,
      ),
    );

    final row = find.byKey(const ValueKey('truck-load-skeletons'));
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text('Esqueleto')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text('Cargados: 6')),
      findsOneWidget,
    );
    expect(find.descendant(of: row, matching: find.text('-1')), findsOneWidget);
  });

  testWidgets('shows the skeletons even before the products arrive', (
    tester,
  ) async {
    await pumpTruck(
      tester,
      skeletons: const TruckSkeletons(
        loaded: 6,
        remaining: 6,
        hasActivity: true,
      ),
    );

    expect(find.byKey(const ValueKey('truck-load-skeletons')), findsOneWidget);
    expect(
      find.text('Todavía no hay carga. Sincronizá para traerla.'),
      findsNothing,
    );
  });

  for (final (name, skeletons) in [
    ('no route today', null),
    (
      'a route without skeleton loads or movements',
      const TruckSkeletons(loaded: 0, remaining: 0, hasActivity: false),
    ),
  ]) {
    testWidgets('no skeleton row with $name', (tester) async {
      await pumpTruck(
        tester,
        products: const [
          Product(
            id: 'p1',
            name: 'Bidón 20L',
            unitLabel: 'Retornable',
            price: 3500,
            available: 12,
          ),
        ],
        skeletons: skeletons,
      );

      expect(find.byKey(const ValueKey('truck-load-skeletons')), findsNothing);
      expect(find.byKey(const ValueKey('truck-load-p1')), findsOneWidget);
    });
  }

  TruckRentalStock dispensers({
    int loaded = 2,
    int remaining = 1,
    bool hasActivity = true,
  }) => TruckRentalStock(
    containerType: 'FRIO_Y_CALOR',
    label: 'Dispenser Frío y Calor',
    truck: TruckContainers(
      loaded: loaded,
      remaining: remaining,
      hasActivity: hasActivity,
    ),
  );

  const rentalRowKey = ValueKey('truck-load-rental-FRIO_Y_CALOR');

  testWidgets('the rental product row shows the rentals still available and '
      'the dispenser gets no row of its own', (tester) async {
    await pumpTruck(
      tester,
      products: const [
        Product(
          id: 'p-rent',
          name: 'Alquiler',
          unitLabel: 'Alquiler mensual del dispenser',
          price: 9000,
          available: 0,
        ),
      ],
      rentals: [
        TruckRentalStock(
          containerType: 'FRIO_Y_CALOR',
          label: 'Dispenser Frío y Calor',
          productIds: const {'p-rent'},
          truck: const TruckContainers(
            loaded: 2,
            remaining: 2,
            hasActivity: true,
          ),
        ),
      ],
    );

    expect(find.byKey(rentalRowKey), findsNothing);
    expect(find.text('Dispenser Frío y Calor'), findsNothing);
    final row = find.byKey(const ValueKey('truck-load-p-rent'));
    expect(find.descendant(of: row, matching: find.text('2')), findsOneWidget);
    expect(find.descendant(of: row, matching: find.text('0')), findsNothing);
  });

  testWidgets('shows the dispensers loaded and the rentals still available '
      '(S16)', (tester) async {
    await pumpTruck(
      tester,
      products: const [
        Product(
          id: 'p1',
          name: 'Bidón 20L',
          unitLabel: 'Retornable',
          price: 3500,
          available: 12,
        ),
      ],
      rentals: [dispensers()],
    );

    final row = find.byKey(rentalRowKey);
    expect(row, findsOneWidget);
    for (final text in [
      'Dispenser Frío y Calor',
      'Cargados: 2',
      'Alquileres disponibles',
      '1',
    ]) {
      expect(
        find.descendant(of: row, matching: find.text(text)),
        findsOneWidget,
      );
    }
    expect(
      tester.getTopLeft(row).dy,
      greaterThan(
        tester.getTopLeft(find.byKey(const ValueKey('truck-load-p1'))).dy,
      ),
    );
  });

  testWidgets('more rentals started than dispensers loaded show below zero '
      'in the destructive color', (tester) async {
    await pumpTruck(tester, rentals: [dispensers(loaded: 1, remaining: -1)]);

    final number = find.descendant(
      of: find.byKey(rentalRowKey),
      matching: find.text('-1'),
    );
    expect(number, findsOneWidget);
    expect(
      tester.widget<Text>(number).style?.color,
      MarilinTokens.light.destructive,
    );
  });

  testWidgets('shows the dispensers even before the products arrive', (
    tester,
  ) async {
    await pumpTruck(tester, rentals: [dispensers()]);

    expect(find.byKey(rentalRowKey), findsOneWidget);
    expect(
      find.text('Todavía no hay carga. Sincronizá para traerla.'),
      findsNothing,
    );
  });

  testWidgets('no dispenser row when the route did not load or move any', (
    tester,
  ) async {
    await pumpTruck(
      tester,
      rentals: [dispensers(loaded: 0, remaining: 0, hasActivity: false)],
    );

    expect(find.byKey(rentalRowKey), findsNothing);
    expect(
      find.text('Todavía no hay carga. Sincronizá para traerla.'),
      findsOneWidget,
    );
  });

  testWidgets('says the truck has no load yet when there are no products', (
    tester,
  ) async {
    await pumpTruck(tester);

    expect(find.text('Carga en la camioneta'), findsOneWidget);
    expect(
      find.text('Todavía no hay carga. Sincronizá para traerla.'),
      findsOneWidget,
    );
  });
}
