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

import '../../support/container_types.dart';
import '../../support/real_fonts.dart';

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

/// Step 3 shows the bidones the customer is left owing when they take more
/// than they hold in favor (S6 D5).
void main() {
  setUpAll(() async {
    expect(await loadRealFonts(), isTrue);
  });

  Future<void> pumpScreen(
    WidgetTester tester, {
    required List<SaleItem> items,
    Set<String> rentalProducts = const {'water'},
  }) async {
    await tester.binding.setSurfaceSize(const Size(360, 1400));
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

  testWidgets('a rental delivery beyond the units in favor shows '
      '"Debe 3 bidones" and nothing to collect', (tester) async {
    await pumpScreen(
      tester,
      items: const [SaleItem(product: _water, quantity: 5)],
    );

    expect(find.text('Entrega de alquiler'), findsOneWidget);
    expect(find.text('Debe 3 bidones'), findsOneWidget);
    expect(find.text('Forma de pago'), findsNothing);
    final style = tester.widget<Text>(find.text('Debe 3 bidones')).style;
    expect(style?.fontSize, greaterThanOrEqualTo(12));
  });

  testWidgets('a mixed cart shows "Debe 3 bidones" under what it charges', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      items: const [
        SaleItem(product: _water, quantity: 5),
        SaleItem(product: _soda, quantity: 2),
      ],
    );

    expect(find.text('Registrar Cobro'), findsOneWidget);
    expect(find.text('Debe 3 bidones'), findsOneWidget);
  });

  testWidgets('without rental products the split leaves no units owed', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      items: const [SaleItem(product: _water, quantity: 5)],
      rentalProducts: const {},
    );

    expect(find.text('Registrar Cobro'), findsOneWidget);
    expect(find.textContaining('Debe 3'), findsNothing);
    expect(find.textContaining('bidones'), findsNothing);
  });
}
