import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/sales/presentation/providers/sale_draft_provider.dart';
import 'package:app/features/sales/presentation/screens/sale_step1_screen.dart';

/// Lets the in-memory database answer; its queries run outside fake time.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// Sale step 1 tells the driver the customer's units in favor are handed
/// over as a rental delivery, not sold (S10).
void main() {
  late AppDatabase db;
  final customer = Customer(
    id: 'c-1',
    name: 'Kiosco Norte',
    addresses: const [],
    preferences: const [],
  );

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-1'),
            name: 'Kiosco Norte',
            serverId: const drift.Value(10),
          ),
        );
    await db
        .into(db.productTable)
        .insert(
          ProductTableCompanion.insert(
            productId: const drift.Value('water'),
            name: 'Bidón 20L',
            price: 6500,
            serverId: const drift.Value(21),
          ),
        );
  });
  tearDown(() => db.close());

  Future<void> holdsInFavor(int units) => db
      .into(db.customerProductCreditTable)
      .insert(
        CustomerProductCreditTableCompanion.insert(
          customerId: 'c-1',
          productId: 'water',
          balance: drift.Value(units),
        ),
      );

  Future<void> pumpSale(
    WidgetTester tester, {
    bool deliveries = true,
    bool subscription = true,
  }) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        rentalDeliveriesEnabledProvider.overrideWithValue(deliveries),
        rentalSubscriptionEnabledProvider.overrideWithValue(subscription),
      ],
    );
    addTearDown(container.dispose);
    container.read(saleDraftProvider.notifier).selectCustomer(customer);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const SaleStep1Screen(),
        ),
      ),
    );
    await _settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  const twoInFavor =
      'Tiene 2 bidones a favor del alquiler. Si todo lo que entregás sale de '
      'ahí, se registra como entrega de alquiler, sin cobro.';

  testWidgets('a customer with units in favor sees the banner above '
      'PRODUCTOS', (tester) async {
    await holdsInFavor(2);
    await pumpSale(tester);

    final banner = find.text(twoInFavor);
    expect(banner, findsOneWidget);
    expect(
      tester.getTopLeft(banner).dy,
      lessThan(tester.getTopLeft(find.text('PRODUCTOS')).dy),
    );
    await unmount(tester);
  });

  testWidgets('in singular for 1 unit', (tester) async {
    await holdsInFavor(1);
    await pumpSale(tester);

    expect(
      find.text(
        'Tiene 1 bidón a favor del alquiler. Si todo lo que entregás sale de '
        'ahí, se registra como entrega de alquiler, sin cobro.',
      ),
      findsOneWidget,
    );
    await unmount(tester);
  });

  testWidgets('no banner without units in favor', (tester) async {
    await holdsInFavor(0);
    await pumpSale(tester);

    expect(find.textContaining('a favor del alquiler'), findsNothing);
    await unmount(tester);
  });

  testWidgets('no banner with rental deliveries off', (tester) async {
    await holdsInFavor(2);
    await pumpSale(tester, deliveries: false);

    expect(find.textContaining('a favor del alquiler'), findsNothing);
    await unmount(tester);
  });

  testWidgets('no banner with the rental subscription off', (tester) async {
    await holdsInFavor(2);
    await pumpSale(tester, subscription: false);

    expect(find.textContaining('a favor del alquiler'), findsNothing);
    await unmount(tester);
  });
}
