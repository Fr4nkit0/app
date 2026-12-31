import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/auth/auth_controller.dart';
import 'package:app/features/customers/presentation/providers/customer_form_provider.dart';
import 'package:app/features/customers/presentation/screens/create_customer_screens.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/route/presentation/screens/route_day_screen.dart';
import 'package:app/features/sync/domain/models/sync_status.dart';
import 'package:app/features/sync/presentation/providers/sync_providers.dart';

import '../../../support/real_fonts.dart';

class _SignedIn extends AuthController {
  @override
  AuthState build() =>
      AuthState(isAuthenticated: true, displayName: 'Esteban Benítez');
}

/// Lets the in-memory database answer; its queries run outside fake time.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// Lets the toasts expire and drops the tree; Drift schedules a
/// zero-duration timer when a watched query is cancelled.
Future<void> _unmount(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 4));
  await tester.pumpWidget(const SizedBox());
  await tester.pump(Duration.zero);
}

/// field-test-4 S7 (L11): "Nuevo cliente" from the Ruta screen asks when
/// the customer is visited.
void main() {
  late AppDatabase db;

  // Wednesday (3 for preferences).
  final now = DateTime(2026, 12, 2, 10, 30);

  setUpAll(() async {
    expect(await loadRealFonts(), isTrue);
  });
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  Future<void> addTodayRoute() async {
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
    for (var i = 1; i <= 2; i++) {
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
              status: drift.Value(i == 1 ? 'done' : 'pending'),
              visitedAt: drift.Value(i == 1 ? DateTime(2026, 12, 2, 9) : null),
            ),
          );
    }
  }

  /// Opens the form from the route and fills the first two steps.
  Future<WidgetRef> openAtVisitStep(
    WidgetTester tester, {
    bool? joinable,
  }) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    late WidgetRef hostRef;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          if (joinable != null)
            todayRouteJoinableProvider.overrideWith((ref) async => joinable),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Consumer(
            builder: (context, ref, _) {
              hostRef = ref;
              return Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          const CreateCustomerScreen(fromRoute: true),
                    ),
                  ),
                  child: const Text('Ruta'),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ruta'));
    await _settle(tester);
    hostRef.read(customerFormProvider.notifier)
      ..updateName('Almacén Sur')
      ..nextStep()
      ..updateStreet('Belgrano 1200')
      ..nextStep();
    await _settle(tester);
    return hostRef;
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Guardar Cliente'));
    await _settle(tester);
  }

  Future<List<CustomerPreferenceTableData>> preferencesNow() =>
      db.select(db.customerPreferenceTable).get();

  Future<List<RouteStopTableData>> newStopsNow() async {
    final customers = await (db.select(
      db.customerTable,
    )..where((t) => t.name.equals('Almacén Sur'))).get();
    return (db.select(db.routeStopTable)..where(
          (t) => t.customerId.isIn([for (final c in customers) c.customerId]),
        ))
        .get();
  }

  Future<List<CustomerPreferenceTableData>> preferences(WidgetTester t) async =>
      (await t.runAsync(preferencesNow))!;
  Future<List<RouteStopTableData>> newStops(WidgetTester t) async =>
      (await t.runAsync(newStopsNow))!;

  testWidgets('"Hoy" is the default and joins today\'s route', (tester) async {
    await tester.runAsync(addTodayRoute);
    await openAtVisitStep(tester);

    expect(find.text('¿Cuándo lo visitás?'), findsOneWidget);
    expect(
      find.text(
        'Lo sumamos a tu ruta de hoy, después de la última parada visitada.',
      ),
      findsOneWidget,
    );
    expect(find.text('El horario de entrega es opcional.'), findsOneWidget);
    // The preference editor starts empty (S6); saving adds today's
    // weekday preference (field test 8, S2).
    expect(
      find.text('Tocá para agregar un horario de entrega'),
      findsOneWidget,
    );
    expect(find.text('Agregar otro horario'), findsOneWidget);
    expect(find.text('Lunes'), findsNothing);

    await save(tester);

    expect(find.text('Cliente sumado a tu ruta de hoy'), findsOneWidget);
    expect(find.byType(CreateCustomerScreen), findsNothing);
    final stop = (await newStops(tester)).single;
    expect(stop.scheduledTime, '10:30:00');
    // Field test 8, S2: without a weekly preference it joins today's
    // weekday folder (Wednesday = 3, all day).
    expect(
      (await preferences(
        tester,
      )).map((p) => (p.dayOfWeek, p.timeWindowStart, p.timeWindowEnd)).toList(),
      [(3, '00:00', null)],
    );
    await _unmount(tester);
  });

  testWidgets('a preference typed in "Hoy" is saved as typed', (tester) async {
    await tester.runAsync(addTodayRoute);
    await openAtVisitStep(tester);

    await tester.tap(find.text('Agregar otro horario'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agregar horario'));
    await _settle(tester);
    expect(find.text('Lunes'), findsOneWidget);

    await save(tester);

    expect(find.text('Cliente sumado a tu ruta de hoy'), findsOneWidget);
    expect((await newStops(tester)).single.scheduledTime, '10:30:00');
    expect(
      [
        for (final p in await preferences(tester))
          (p.dayOfWeek, p.timeWindowStart, p.timeWindowEnd),
      ],
      [(1, '09:00', '12:00')],
    );
    await _unmount(tester);
  });

  testWidgets('switching to "Otro día" brings back the default preference, '
      'which stays required', (tester) async {
    await openAtVisitStep(tester);

    await tester.tap(find.text('Otro día'));
    await _settle(tester);

    expect(find.text('Lunes'), findsOneWidget);
    expect(find.text('Tocá para agregar un horario de entrega'), findsNothing);

    await tester.tap(find.byTooltip('Quitar'));
    await _settle(tester);

    expect(find.text('Lunes'), findsOneWidget);
    expect(find.text('At least one preference is required.'), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('without a route of today "Hoy" says so and saves the '
      'customer with today\'s preference, without a stop', (tester) async {
    await openAtVisitStep(tester);

    expect(find.text('No tenés una ruta de hoy para sumarlo.'), findsOneWidget);

    await save(tester);

    expect(
      find.text('Cliente guardado. No tenés una ruta de hoy para sumarlo.'),
      findsOneWidget,
    );
    expect(await newStops(tester), isEmpty);
    // Field test 8, S2: without a weekly preference it joins today's
    // weekday folder (Wednesday = 3, all day).
    expect(
      (await preferences(
        tester,
      )).map((p) => (p.dayOfWeek, p.timeWindowStart, p.timeWindowEnd)).toList(),
      [(3, '00:00', null)],
    );
    await _unmount(tester);
  });

  testWidgets('the save toast follows what was saved, not what the form '
      'expected: no stop added means no route today (T8 A3)', (tester) async {
    // The form still believes today's route can take the customer.
    await openAtVisitStep(tester, joinable: true);

    await save(tester);

    expect(
      find.text('Cliente guardado. No tenés una ruta de hoy para sumarlo.'),
      findsOneWidget,
    );
    expect(find.text('Cliente sumado a tu ruta de hoy'), findsNothing);
    expect(await newStops(tester), isEmpty);
    await _unmount(tester);
  });

  testWidgets('"Otro día" saves only the weekly preference picked, with no '
      'stop today', (tester) async {
    await tester.runAsync(addTodayRoute);
    await openAtVisitStep(tester);

    await tester.tap(find.text('Otro día'));
    await _settle(tester);
    expect(
      find.text('Elegí el día y el horario en que lo visitás cada semana.'),
      findsOneWidget,
    );
    // The form's preference editor: Lunes 09:00–18:00 by default.
    expect(find.text('Agregar otro horario'), findsOneWidget);
    expect(find.text('Lunes'), findsOneWidget);

    await save(tester);

    expect(find.text('Cliente guardado exitosamente'), findsOneWidget);
    expect(await newStops(tester), isEmpty);
    expect(
      [
        for (final p in await preferences(tester))
          (p.dayOfWeek, p.timeWindowStart, p.timeWindowEnd),
      ],
      [(1, '09:00', '18:00')],
    );
    final orders = await tester.runAsync(
      () => (db.select(
        db.pendingChangeTable,
      )..where((t) => t.entity.isIn(['route_stop', 'route_stop_order']))).get(),
    );
    expect(orders, isEmpty);
    await _unmount(tester);
  });

  testWidgets('the Ruta screen offers "Nuevo cliente", which opens the form '
      'asking when to visit', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          authControllerProvider.overrideWith(_SignedIn.new),
          syncStatusProvider.overrideWith(
            (ref) => Stream.value(
              const SyncStatus(lastResult: SyncCycleResult.success),
            ),
          ),
          syncRunningProvider.overrideWith((ref) => Stream.value(false)),
          routeAllStopsProvider.overrideWith(
            (ref) => Stream.value(const <RouteStop>[]),
          ),
          routeDayProvider.overrideWith(
            (ref) => Stream.value(const <RouteStop>[]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const RouteDayScreen(),
        ),
      ),
    );
    await _settle(tester);

    await tester.tap(find.byKey(RouteDayScreen.newCustomerKey));
    await _settle(tester);

    final screen = tester.widget<CreateCustomerScreen>(
      find.byType(CreateCustomerScreen),
    );
    expect(screen.fromRoute, isTrue);
    await _unmount(tester);
  });
}
