import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/domain/models/customer_container_balance.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale_draft_state.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/presentation/providers/sale_draft_provider.dart';
import 'package:app/features/sales/presentation/screens/sale_step3_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/container_types.dart';
import '../../support/real_fonts.dart';

/// 3 Bidón 20L at 6500 for a customer with 2 units in favor.
class _PreparedDraft extends SaleDraft {
  @override
  SaleDraftState build() => SaleDraftState(
    customer: Customer(
      id: 'c-1',
      name: 'Kiosco Norte',
      addresses: const [],
      preferences: const [],
    ),
    items: const [
      SaleItem(
        product: Product(
          id: 'water',
          name: 'Bidón 20L',
          unitLabel: '',
          price: 6500,
        ),
        quantity: 3,
      ),
    ],
    paymentMethod: PaymentMethod.cash,
    unitsInFavor: const {'water': 2},
  );
}

/// The units in favor applied in step 3 (S13).
void main() {
  setUpAll(() async {
    expect(await loadRealFonts(), isTrue);
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          saleDraftProvider.overrideWith(_PreparedDraft.new),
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

  testWidgets('shows the units applied and charges the rest; turned off it '
      'charges them all', (tester) async {
    await pumpScreen(tester);

    expect(find.text('\$6.500'), findsWidgets);
    expect(find.text('2 Bidón 20L a favor'), findsOneWidget);
    expect(find.text('3× Bidón 20L (2 a favor)'), findsOneWidget);
    final toggle = find.byKey(SaleStep3ClientCard.useUnitsInFavorKey);
    expect(toggle, findsOneWidget);

    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(find.text('\$19.500'), findsWidgets);
    expect(find.text('2 Bidón 20L a favor'), findsNothing);
    expect(find.text('3× Bidón 20L'), findsOneWidget);
  });
}
