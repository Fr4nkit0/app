import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/auth/auth_controller.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/products/presentation/providers/product_list_provider.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/route/presentation/screens/route_day_screen.dart';
import 'package:app/features/route/presentation/widgets/route_stop_card.dart';
import 'package:app/features/sync/domain/models/sync_status.dart';
import 'package:app/features/sync/presentation/providers/sync_providers.dart';
import 'package:app/features/visits/domain/reschedule_time.dart';

import '../../../support/real_fonts.dart';

class _SignedIn extends AuthController {
  @override
  AuthState build() => AuthState(isAuthenticated: true, displayName: 'Esteban');
}

RouteStop _stop(
  String id,
  String name, {
  StopStatus status = StopStatus.pending,
  String? rescheduledFromStopId,
  DateTime? rescheduledFromDate,
  DayReschedule? rescheduledToDay,
}) => RouteStop(
  id: id,
  customer: Customer(
    id: 'c-$id',
    name: name,
    addresses: const [],
    preferences: const [],
  ),
  status: status,
  scheduledAt: DateTime(2026, 12, 9, 9),
  rescheduledFromStopId: rescheduledFromStopId,
  rescheduledFromDate: rescheduledFromDate,
  rescheduledToDay: rescheduledToDay,
);

void main() {
  setUpAll(() async {
    expect(await loadRealFonts(), isTrue);
  });
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  final stops = [
    _stop('1', 'Kiosco Norte'),
    _stop(
      '2',
      'Almacén Rosa',
      status: StopStatus.rescheduled,
      rescheduledToDay: DayReschedule(DateTime(2026, 12, 15)),
    ),
    _stop('3', 'Panadería Sol', status: StopStatus.rescheduled),
    _stop(
      '4',
      'Verdulería Luz',
      status: StopStatus.rescheduled,
      rescheduledToDay: DayReschedule(DateTime(2026, 12, 11)),
    ),
    _stop('5', 'Ferretería Mar', rescheduledFromStopId: 'x'),
  ];

  Future<ProviderContainer> pumpRoute(
    WidgetTester tester, {
    List<Product> products = const [],
    StopStatus? status,
    List<RouteStop>? routeStops,
  }) async {
    await tester.binding.setSurfaceSize(const Size(360, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final container = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith(_SignedIn.new),
        syncStatusProvider.overrideWith(
          (ref) => Stream.value(
            const SyncStatus(lastResult: SyncCycleResult.success),
          ),
        ),
        syncRunningProvider.overrideWith((ref) => Stream.value(false)),
        routeAllStopsProvider.overrideWith(
          (ref) => Stream.value(routeStops ?? stops),
        ),
        productListProvider.overrideWith((ref) => Stream.value(products)),
      ],
    );
    addTearDown(container.dispose);
    container.read(routeStopFilterProvider.notifier).setStatus(status);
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
    return container;
  }

  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  testWidgets('Reprogramadas lists today first, then each other day in '
      'day order', (tester) async {
    await pumpRoute(tester, status: StopStatus.rescheduled);

    expect(find.text('REPROGRAMADAS HOY'), findsOneWidget);
    expect(find.text('PARA EL VIERNES 11/12'), findsOneWidget);
    expect(find.text('PARA EL MARTES 15/12'), findsOneWidget);
    expect(find.text('Kiosco Norte'), findsNothing);
    expect(find.byType(RouteStopCard), findsNWidgets(4));

    final today = top(tester, 'REPROGRAMADAS HOY');
    final friday = top(tester, 'PARA EL VIERNES 11/12');
    final tuesday = top(tester, 'PARA EL MARTES 15/12');
    expect(today, lessThan(top(tester, 'Panadería Sol')));
    expect(top(tester, 'Panadería Sol'), lessThan(friday));
    expect(top(tester, 'Ferretería Mar'), lessThan(friday));
    expect(friday, lessThan(top(tester, 'Verdulería Luz')));
    expect(top(tester, 'Verdulería Luz'), lessThan(tuesday));
    expect(tuesday, lessThan(top(tester, 'Almacén Rosa')));

    // Each header carries how many stops it holds.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('route-section-today')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(ValueKey('route-section-to-${DateTime(2026, 12, 15)}')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Reprogramadas lists today first, then one section per origin '
      'day newest first, then the other target days (S12)', (tester) async {
    await pumpRoute(
      tester,
      status: StopStatus.rescheduled,
      routeStops: [
        _stop('1', 'Kiosco Norte'),
        _stop('6', 'Walter Cruz', rescheduledFromDate: DateTime(2026, 12, 8)),
        _stop('7', 'Diego Torres', rescheduledFromDate: DateTime(2026, 12, 4)),
        _stop('3', 'Ana Escudero', status: StopStatus.rescheduled),
        _stop(
          '8',
          'Andrea Zerpa',
          status: StopStatus.done,
          rescheduledFromDate: DateTime(2026, 12, 8),
        ),
        _stop(
          '4',
          'Verdulería Luz',
          status: StopStatus.rescheduled,
          rescheduledToDay: DayReschedule(DateTime(2026, 12, 11)),
        ),
        _stop('5', 'Gimnasio El Milagro', rescheduledFromStopId: 'x'),
      ],
    );

    expect(find.text('Kiosco Norte'), findsNothing);
    expect(find.text('PARA HOY'), findsNothing);
    expect(find.byType(RouteStopCard), findsNWidgets(6));

    final today = top(tester, 'REPROGRAMADAS HOY');
    final tuesday = top(tester, 'DESDE EL MARTES 8/12');
    final friday = top(tester, 'DESDE EL VIERNES 4/12');
    final target = top(tester, 'PARA EL VIERNES 11/12');

    expect(today, lessThan(top(tester, 'Ana Escudero')));
    expect(
      top(tester, 'Ana Escudero'),
      lessThan(top(tester, 'Gimnasio El Milagro')),
    );
    expect(top(tester, 'Gimnasio El Milagro'), lessThan(tuesday));
    expect(tuesday, lessThan(top(tester, 'Walter Cruz')));
    expect(top(tester, 'Walter Cruz'), lessThan(top(tester, 'Andrea Zerpa')));
    expect(top(tester, 'Andrea Zerpa'), lessThan(friday));
    expect(friday, lessThan(top(tester, 'Diego Torres')));
    expect(top(tester, 'Diego Torres'), lessThan(target));
    expect(target, lessThan(top(tester, 'Verdulería Luz')));

    for (final (key, count) in [
      ('route-section-today', '2'),
      ('route-section-from-${DateTime(2026, 12, 8)}', '2'),
      ('route-section-from-${DateTime(2026, 12, 4)}', '1'),
      ('route-section-to-${DateTime(2026, 12, 11)}', '1'),
    ]) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.text(count),
        ),
        findsOneWidget,
        reason: key,
      );
    }

    expect(find.text('Reprogramada desde el martes 8/12'), findsNWidgets(2));
    expect(find.text('Reprogramada desde el viernes 4/12'), findsOneWidget);
  });

  testWidgets('other filters keep a plain list without sections', (
    tester,
  ) async {
    await pumpRoute(tester, status: StopStatus.pending);

    expect(find.text('REPROGRAMADAS HOY'), findsNothing);
    expect(find.text('Kiosco Norte'), findsOneWidget);
  });

  testWidgets('the route shows no low-stock banner even with a low jug', (
    tester,
  ) async {
    await pumpRoute(
      tester,
      products: const [
        Product(
          id: 'p1',
          name: 'Bidón 20L',
          unitLabel: 'u',
          price: 1000,
          available: 1,
        ),
      ],
    );

    expect(find.textContaining('Stock bajo'), findsNothing);
  });
}
