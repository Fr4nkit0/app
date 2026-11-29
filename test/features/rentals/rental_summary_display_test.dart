import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/auth/auth_controller.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/presentation/providers/customer_count_provider.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/models/units_in_favor.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/route/presentation/screens/route_day_screen.dart';
import 'package:app/features/route/presentation/widgets/next_stop_card.dart';
import 'package:app/features/route/presentation/widgets/route_stop_card.dart';
import 'package:app/features/sales/presentation/providers/sale_repository_provider.dart';
import 'package:app/features/sync/domain/models/sync_status.dart';
import 'package:app/features/sync/presentation/providers/sync_providers.dart';
import 'package:app/features/visits/presentation/providers/visit_repository_provider.dart';
import 'package:app/features/visits/presentation/screens/visit_screen.dart';

class _SignedIn extends AuthController {
  @override
  AuthState build() => AuthState(isAuthenticated: true, displayName: 'Esteban');
}

RouteStop _stop(String id, {int debt = 0}) => RouteStop(
  id: id,
  customer: Customer(
    id: 'c-$id',
    name: 'Cliente $id',
    addresses: const [],
    preferences: const [],
    debtAmount: debt,
  ),
  status: StopStatus.pending,
  scheduledAt: DateTime(2026, 11, 28, 9),
);

const _summary = 'Alquiler · 3 bidones a favor · debe \$43.000';

/// The rental summary on the stop cards and the visit (S16 a), only with
/// the rental flag.
void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('route stop cards', () {
    Future<void> pumpRoute(
      WidgetTester tester, {
      required bool flag,
      required List<RouteStop> stops,
      Map<String, int> rentalUnits = const {},
    }) async {
      await tester.binding.setSurfaceSize(const Size(400, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rentalSubscriptionEnabledProvider.overrideWithValue(flag),
            if (flag)
              activeRentalUnitsProvider.overrideWith(
                (ref) => Stream.value(rentalUnits),
              ),
            authControllerProvider.overrideWith(_SignedIn.new),
            syncStatusProvider.overrideWith(
              (ref) => Stream.value(
                SyncStatus(
                  lastCycleAt: DateTime(2026, 11, 28, 8),
                  lastResult: SyncCycleResult.success,
                  pendingCount: 0,
                ),
              ),
            ),
            syncRunningProvider.overrideWith((ref) => Stream.value(false)),
            routeAllStopsProvider.overrideWith((ref) => Stream.value(stops)),
            routeDayProvider.overrideWith((ref) => Stream.value(stops)),
            for (final s in stops)
              customerContainerBalancesProvider(
                s.customer.id,
              ).overrideWith((ref) => Stream.value([])),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const RouteDayScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder inCard(Finder f) =>
        find.descendant(of: find.byType(RouteStopCard), matching: f);
    Finder inHero(Finder f) =>
        find.descendant(of: find.byType(NextStopCard), matching: f);

    testWidgets('with the flag on a customer with an active rental shows the '
        'summary on its card and the next-stop hero', (tester) async {
      await pumpRoute(
        tester,
        flag: true,
        stops: [_stop('s-1', debt: 43000), _stop('s-2', debt: 500)],
        rentalUnits: {'c-s-1': 3},
      );

      expect(inCard(find.text(_summary)), findsOneWidget);
      expect(inHero(find.text(_summary)), findsOneWidget);
      // The summary carries the debt; the card does not repeat it.
      expect(inCard(find.text('Debe \$43.000')), findsNothing);
      // A customer without an active rental keeps the plain debt.
      expect(inCard(find.textContaining('Alquiler')), findsOneWidget);
      expect(inCard(find.text('Debe \$500')), findsOneWidget);
    });

    testWidgets('with the flag off nothing of it shows', (tester) async {
      await pumpRoute(
        tester,
        flag: false,
        stops: [_stop('s-1', debt: 43000)],
      );

      expect(find.textContaining('Alquiler'), findsNothing);
      expect(inCard(find.text('Debe \$43.000')), findsOneWidget);
    });
  });

  group('visit', () {
    final stop = _stop('s-1', debt: 43000);

    Future<void> pumpVisit(WidgetTester tester, {required bool flag}) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rentalSubscriptionEnabledProvider.overrideWithValue(flag),
            if (flag) ...[
              customerActiveRentalsProvider('c-s-1').overrideWith(
                (_) => Stream.value(const [
                  CustomerRental(
                    id: 'r-1',
                    customerId: 'c-s-1',
                    productId: 'rental',
                    productName: 'Alquiler',
                  ),
                ]),
              ),
              customerUnitsInFavorProvider('c-s-1').overrideWith(
                (_) => Stream.value(const [
                  UnitsInFavor(
                    productId: 'water',
                    productName: 'Bidón 20L',
                    units: 3,
                  ),
                ]),
              ),
            ],
            routeStopByIdProvider('s-1').overrideWithValue(stop),
            customerBalanceProvider('c-s-1').overrideWith(
              (_) => Stream.value(43000),
            ),
            customerByIdProvider('c-s-1').overrideWith(
              (_) => Stream.value(null),
            ),
            stopSalesProvider('s-1').overrideWith((_) => Stream.value([])),
            visitPaymentsProvider('s-1').overrideWith((_) => Stream.value([])),
            visitMovementsProvider('s-1').overrideWith((_) async => []),
            customerContainerBalancesProvider(
              'c-s-1',
            ).overrideWith((_) => Stream.value([])),
            containerTypesProvider.overrideWith((_) => Stream.value([])),
            visitOutcomesProvider.overrideWith((_) => Stream.value(const [])),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const VisitScreen(stopId: 's-1'),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
    }

    testWidgets('with the flag on shows the summary in "Cuenta y envases"', (
      tester,
    ) async {
      await pumpVisit(tester, flag: true);

      expect(find.text(_summary), findsOneWidget);
      expect(
        tester.getTopLeft(find.text(_summary)).dy,
        greaterThan(tester.getTopLeft(find.text('CUENTA Y ENVASES')).dy),
      );
    });

    testWidgets('with the flag off nothing of it shows', (tester) async {
      await pumpVisit(tester, flag: false);

      expect(find.textContaining('Alquiler'), findsNothing);
    });
  });
}
