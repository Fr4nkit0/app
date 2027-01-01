import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/app_version_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/auth/auth_controller.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/products/presentation/providers/product_list_provider.dart';
import 'package:app/features/profile/providers/truck_rental_stock_provider.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/sync/domain/models/sync_status.dart';
import 'package:app/features/sync/presentation/providers/sync_providers.dart';
import 'package:app/features/truck/truck_screen.dart';

class _SignedIn extends AuthController {
  @override
  AuthState build() =>
      AuthState(isAuthenticated: true, displayName: 'Esteban Benítez');
}

/// S3: while the truck load is read the card shows a skeleton, not a
/// spinner.
void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets('shows a skeleton while the truck load is read', (tester) async {
    final pending = StreamController<List<Product>>();
    addTearDown(pending.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          driverExpensesEnabledProvider.overrideWithValue(false),
          productListProvider.overrideWith((ref) => pending.stream),
          truckSkeletonsProvider.overrideWith((ref) => Stream.value(null)),
          truckRentalStockProvider.overrideWith((ref) async => const []),
          authControllerProvider.overrideWith(_SignedIn.new),
          syncStatusProvider.overrideWith(
            (ref) => Stream.value(const SyncStatus()),
          ),
          syncRunningProvider.overrideWith((ref) => Stream.value(false)),
          routeAllStopsProvider.overrideWith(
            (ref) => Stream.value(const <RouteStop>[]),
          ),
          routeDayProvider.overrideWith(
            (ref) => Stream.value(const <RouteStop>[]),
          ),
          appVersionProvider.overrideWith((ref) async => '1.0.0 (1)'),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const TruckScreen(),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Carga en la camioneta'), findsOneWidget);
    expect(find.bySemanticsLabel('Cargando'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
