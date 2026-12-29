import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/domain/models/customer_container_balance.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/sales/domain/models/sale_draft_state.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/presentation/providers/sale_draft_provider.dart';
import 'package:app/features/sales/presentation/screens/sale_step3_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/container_types.dart';
import '../../../../support/real_fonts.dart';

const _water = Product(
  id: 'water',
  name: 'Bidón 20L',
  unitLabel: '',
  price: 6500,
);
const _soda = Product(id: 'soda', name: 'Soda 2L', unitLabel: '', price: 1000);

class _PreparedDraft extends SaleDraft {
  _PreparedDraft(this.items, this.rentalProducts);

  final List<SaleItem> items;
  final Set<String> rentalProducts;

  @override
  SaleDraftState build() => SaleDraftState(
    customer: Customer(
      id: 'c-1',
      name: 'Kiosco Norte',
      addresses: const [],
      preferences: const [],
    ),
    items: items,
    unitsInFavor: const {'water': 2},
    rentalProducts: rentalProducts,
  );
}

const _three =
    'El cliente quedará debiendo 3 bidones de agua. Se descontarán en el '
    'ciclo del mes siguiente.';
const _one =
    'El cliente quedará debiendo 1 bidón de agua. Se descontarán en el '
    'ciclo del mes siguiente.';

/// S6 (field-test-8): step 3 warns that the customer is left owing bidones.
void main() {
  setUpAll(() async {
    expect(await loadRealFonts(), isTrue);
  });

  Future<void> pumpScreen(
    WidgetTester tester, {
    required List<SaleItem> items,
    Set<String> rentalProducts = const {'water'},
  }) async {
    await tester.binding.setSurfaceSize(const Size(360, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          rentalDeliveriesEnabledProvider.overrideWithValue(true),
          saleDraftProvider.overrideWith(
            () => _PreparedDraft(items, rentalProducts),
          ),
          customerBalanceProvider.overrideWith((ref, id) => Stream.value(0)),
          customerContainerBalancesProvider.overrideWith(
            (ref, id) => Stream.value(const <CustomerContainerBalance>[]),
          ),
          containerTypesProvider.overrideWith(
            (ref) => Stream.value(catalogContainerTypes),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const SaleStep3Screen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a rental delivery owing 3 shows the warning and keeps '
      '"Debe 3 bidones"', (tester) async {
    await pumpScreen(
      tester,
      items: const [SaleItem(product: _water, quantity: 5)],
    );

    expect(find.text(_three), findsOneWidget);
    expect(find.text('Debe 3 bidones'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
  });

  testWidgets('a mixed cart owing 1 shows the singular warning', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      items: const [
        SaleItem(product: _water, quantity: 3),
        SaleItem(product: _soda, quantity: 2),
      ],
    );

    expect(find.text('Registrar Cobro'), findsOneWidget);
    expect(find.text(_one), findsOneWidget);
  });

  testWidgets('no warning while the units in favor cover the delivery', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      items: const [SaleItem(product: _water, quantity: 2)],
    );

    expect(find.textContaining('quedará debiendo'), findsNothing);
  });

  testWidgets('no warning without rental products', (tester) async {
    await pumpScreen(
      tester,
      items: const [SaleItem(product: _water, quantity: 5)],
      rentalProducts: const {},
    );

    expect(find.textContaining('quedará debiendo'), findsNothing);
  });
}
