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
import 'package:app/features/route/presentation/widgets/low_stock_banner.dart';
import 'package:app/features/route/presentation/widgets/route_progress_line.dart';
import 'package:app/features/sync/domain/models/sync_status.dart';
import 'package:app/features/sync/presentation/providers/sync_providers.dart';

import '../../../support/real_fonts.dart';

class _SignedIn extends AuthController {
  @override
  AuthState build() => AuthState(isAuthenticated: true, displayName: 'Esteban');
}

RouteStop _stop(String id, String name) => RouteStop(
  id: id,
  customer: Customer(
    id: 'c-$id',
    name: name,
    addresses: const [],
    preferences: const [],
  ),
  status: StopStatus.pending,
  scheduledAt: DateTime(2026, 12, 5, 9),
);

Product _product(String id, String name, int? available) => Product(
  id: id,
  name: name,
  unitLabel: 'u',
  price: 1000,
  available: available,
);

void main() {
  setUpAll(() async {
    expect(await loadRealFonts(), isTrue);
  });
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  final stops = [_stop('1', 'Kiosco Norte'), _stop('2', 'Almacén Rosa')];

  Future<void> pumpRoute(WidgetTester tester, List<Product> products) async {
    await tester.binding.setSurfaceSize(const Size(360, 1600));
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
        routeAllStopsProvider.overrideWith((ref) => Stream.value(stops)),
        productListProvider.overrideWith((ref) => Stream.value(products)),
      ],
    );
    addTearDown(container.dispose);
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
  }

  testWidgets('the route warns about a 20L jug at 5 units or less', (
    tester,
  ) async {
    await pumpRoute(tester, [
      _product('p1', 'Bidón 20L', 3),
      _product('p2', 'Bidón 12L', 6),
      _product('p3', 'Sifón 1.5L', 0),
    ]);

    expect(find.byType(LowStockBanner), findsOneWidget);
    expect(
      find.text('Stock bajo en el camión: Bidón 20L (quedan 3)'),
      findsOneWidget,
    );
  });

  testWidgets('a jug without stock reads "sin stock" and both jugs are '
      'listed', (tester) async {
    await pumpRoute(tester, [
      _product('p1', 'Bidón 20L', 5),
      _product('p2', 'Bidón 12L', 0),
    ]);

    expect(
      find.text(
        'Stock bajo en el camión: Bidón 20L (quedan 5), Bidón 12L (sin stock)',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the banner sits between the progress and the stop list', (
    tester,
  ) async {
    await pumpRoute(tester, [_product('p1', 'Bidón 20L', 1)]);

    final bannerTop = tester.getTopLeft(find.byType(LowStockBanner)).dy;
    expect(
      find.text('Stock bajo en el camión: Bidón 20L (queda 1)'),
      findsOneWidget,
    );
    expect(
      bannerTop,
      greaterThan(tester.getBottomLeft(find.byType(RouteProgressLine)).dy),
    );
    expect(
      bannerTop,
      lessThan(tester.getTopLeft(find.text('Almacén Rosa')).dy),
    );
  });

  testWidgets('no banner when no jug is low', (tester) async {
    await pumpRoute(tester, [
      _product('p1', 'Bidón 20L', 6),
      _product('p2', 'Bidón 12L', 40),
      _product('p3', 'Soda 2L', 0),
    ]);

    expect(find.byType(LowStockBanner), findsNothing);
    expect(find.textContaining('Stock bajo'), findsNothing);
  });
}
