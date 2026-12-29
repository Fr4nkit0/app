import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/sales/domain/models/sale_draft_state.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/presentation/providers/sale_draft_provider.dart';
import 'package:app/features/sales/presentation/screens/sale_step1_screen.dart';

const _water = Product(
  id: 'water',
  name: 'Bidón 20L',
  unitLabel: '',
  price: 6500,
);

/// A customer with 2 bidones in favor and an active rental that includes
/// them, products not picked yet.
class _RentalCustomerDraft extends SaleDraft {
  @override
  SaleDraftState build() => SaleDraftState(
    customer: Customer(
      id: 'c-1',
      name: 'Kiosco Norte',
      addresses: const [],
      preferences: const [],
    ),
    unitsInFavor: const {'water': 2},
    rentalProducts: const {'water'},
  );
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

/// S6 (field-test-8): while picking products, the warning that the customer
/// is left owing bidones follows the quantities live.
void main() {
  late AppDatabase db;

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
    await db
        .into(db.customerProductCreditTable)
        .insert(
          CustomerProductCreditTableCompanion.insert(
            customerId: 'c-1',
            productId: 'water',
            balance: const drift.Value(2),
          ),
        );
  });
  tearDown(() => db.close());

  testWidgets('appears past the units in favor, updates and goes away as the '
      'quantity changes, next to the info banner', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        rentalDeliveriesEnabledProvider.overrideWithValue(true),
        saleDraftProvider.overrideWith(_RentalCustomerDraft.new),
      ],
    );
    addTearDown(container.dispose);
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

    const info =
        'Tiene 2 bidones a favor del alquiler. Si todo lo que entregás sale de '
        'ahí, se registra como entrega de alquiler, sin cobro.';
    expect(find.text(info), findsOneWidget);
    expect(find.textContaining('quedará debiendo'), findsNothing);

    final notifier = container.read(saleDraftProvider.notifier);
    notifier.setQuantity(const SaleItem(product: _water, quantity: 0), 3);
    await tester.pump();
    expect(
      find.text(
        'El cliente quedará debiendo 1 bidón de agua. Se descontarán en el '
        'ciclo del mes siguiente.',
      ),
      findsOneWidget,
    );
    expect(find.text(info), findsOneWidget);

    notifier.setQuantity(const SaleItem(product: _water, quantity: 0), 5);
    await tester.pump();
    expect(
      find.text(
        'El cliente quedará debiendo 3 bidones de agua. Se descontarán en el '
        'ciclo del mes siguiente.',
      ),
      findsOneWidget,
    );

    notifier.setQuantity(const SaleItem(product: _water, quantity: 0), 2);
    await tester.pump();
    expect(find.textContaining('quedará debiendo'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  });
}
