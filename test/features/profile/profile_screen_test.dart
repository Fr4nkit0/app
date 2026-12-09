import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/providers/app_version_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';
import 'package:app/features/expenses/presentation/providers/driver_expense_providers.dart';
import 'package:app/features/expenses/presentation/screens/expenses_screen.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/core/theme/theme_mode_controller.dart';
import 'package:app/features/auth/auth_controller.dart';
import 'package:app/features/history/presentation/widgets/history_sync_status_card.dart';
import 'package:app/features/inventory/domain/models/truck_skeletons.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/products/presentation/providers/product_list_provider.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/profile/models/truck_rental_stock.dart';
import 'package:app/features/profile/profile_screen.dart';
import 'package:app/features/profile/providers/truck_rental_stock_provider.dart';
import 'package:app/features/profile/widgets/profile_avatar.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/route/presentation/screens/route_day_screen.dart';
import 'package:app/features/sync/domain/models/sync_status.dart';
import 'package:app/features/sync/presentation/providers/sync_providers.dart';

import '../../support/real_fonts.dart';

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

  Future<ProviderContainer> pumpProfile(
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
          home: const ProfileScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('with the expenses flag on shows the day expenses and opens '
      'them', (tester) async {
    await pumpProfile(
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
    await pumpProfile(tester);

    expect(find.text('Gastos del día'), findsNothing);
    expect(find.text('Ver gastos'), findsNothing);
  });

  testWidgets('shows who is signed in', (tester) async {
    await pumpProfile(tester);

    expect(find.text('Mi perfil'), findsOneWidget);
    expect(find.text('Esteban Benítez'), findsOneWidget);
    expect(find.widgetWithText(ProfileAvatar, 'EB'), findsOneWidget);
  });

  testWidgets('shows what each product has left on the truck', (tester) async {
    await pumpProfile(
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
      tester.getTopLeft(section).dy,
      lessThan(tester.getTopLeft(find.text('Sincronización')).dy),
    );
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
    await pumpProfile(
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
    await pumpProfile(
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
      await pumpProfile(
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
    await pumpProfile(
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
    expect(
      find.descendant(of: row, matching: find.text('2')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text('0')),
      findsNothing,
    );
  });

  testWidgets('shows the dispensers loaded and the rentals still available '
      '(S16)', (tester) async {
    await pumpProfile(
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
    await pumpProfile(tester, rentals: [dispensers(loaded: 1, remaining: -1)]);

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
    await pumpProfile(tester, rentals: [dispensers()]);

    expect(find.byKey(rentalRowKey), findsOneWidget);
    expect(
      find.text('Todavía no hay carga. Sincronizá para traerla.'),
      findsNothing,
    );
  });

  testWidgets('no dispenser row when the route did not load or move any', (
    tester,
  ) async {
    await pumpProfile(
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
    await pumpProfile(tester);

    expect(find.text('Carga en la camioneta'), findsOneWidget);
    expect(
      find.text('Todavía no hay carga. Sincronizá para traerla.'),
      findsOneWidget,
    );
  });

  testWidgets('shows how the sync is doing', (tester) async {
    await pumpProfile(
      tester,
      status: SyncStatus(
        lastCycleAt: DateTime(2026, 10, 28, 9, 5),
        lastResult: SyncCycleResult.success,
        pendingCount: 2,
      ),
    );

    expect(find.byType(HistorySyncStatusCard), findsOneWidget);
    expect(find.text('Sincronizado a las 09:05'), findsOneWidget);
    expect(find.text('2 pendientes · 0 rechazados'), findsOneWidget);
  });

  testWidgets(
    'offers the phone theme, light and dark, starting on the phone theme',
    (tester) async {
      final container = await pumpProfile(tester);

      expect(find.text('Sistema'), findsOneWidget);
      expect(find.text('Claro'), findsOneWidget);
      expect(find.text('Oscuro'), findsOneWidget);
      expect(container.read(themeModeProvider), ThemeMode.system);
    },
  );

  testWidgets('choosing Oscuro switches and saves the theme', (tester) async {
    final container = await pumpProfile(tester);
    await tester.scrollUntilVisible(
      find.text('Oscuro'),
      200,
      scrollable: find.byType(Scrollable),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Oscuro'));
    await tester.pumpAndSettle();

    expect(container.read(themeModeProvider), ThemeMode.dark);
    expect(
      await const FlutterSecureStorage().read(
        key: ThemeModeController.storageKey,
      ),
      'dark',
    );
  });

  for (final (width, scale) in [(360.0, 1.0), (411.0, 1.0), (360.0, 1.3)]) {
    testWidgets(
      'the theme labels stay on one line at ${width.toInt()} dp, text x$scale',
      (tester) async {
        expect(
          await loadRealFonts(),
          isTrue,
          reason: 'Roboto was not found in the Flutter SDK cache',
        );
        await tester.binding.setSurfaceSize(Size(width, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        await pumpProfile(tester);

        // "Claro" is short enough to never wrap: the other labels match its height.
        final oneLine = tester.getSize(find.text('Claro')).height;
        for (final label in ['Sistema', 'Oscuro']) {
          final paragraph = tester.renderObject<RenderParagraph>(
            find.text(label),
          );
          expect(paragraph.size.height, oneLine, reason: '$label wraps');
          expect(paragraph.didExceedMaxLines, isFalse, reason: '$label is cut');
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  Future<void> scrollToSignOut(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      find.text('Cerrar sesión'),
      200,
      scrollable: find.byType(Scrollable),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('has the sign out action', (tester) async {
    await pumpProfile(tester);
    await scrollToSignOut(tester);

    expect(
      find.widgetWithText(OutlinedButton, 'Cerrar sesión'),
      findsOneWidget,
    );
    expect(find.textContaining('sin sincronizar'), findsNothing);
  });

  testWidgets('shows the app version under the driver role', (tester) async {
    await pumpProfile(tester);

    final version = find.text('Versión 1.0.0 (1)');
    expect(version, findsOneWidget);
    expect(
      tester.getTopLeft(version).dy,
      greaterThan(tester.getTopLeft(find.text('Repartidor')).dy),
    );
    expect(
      tester.getTopLeft(version).dy,
      lessThan(tester.getTopLeft(find.text('Sincronización')).dy),
    );
  });

  testWidgets('warns before signing out with changes still pending', (
    tester,
  ) async {
    await pumpProfile(tester, status: const SyncStatus(pendingCount: 1));
    await scrollToSignOut(tester);

    expect(
      find.text(
        'Tenés 1 cambio sin sincronizar. Sincronizá antes de cerrar sesión.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the identity row on the route screen opens the profile', (
    tester,
  ) async {
    final container = makeContainer();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const RouteDayScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('¡Hola, Esteban!'));
    await tester.pumpAndSettle();

    expect(find.byType(ProfileScreen), findsOneWidget);
  });
}
