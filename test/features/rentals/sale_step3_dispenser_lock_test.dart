import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/domain/models/customer_container_balance.dart';
import 'package:app/features/inventory/domain/return_locks.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/domain/models/sale_draft_state.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';
import 'package:app/features/sales/presentation/providers/register_sale_usecase_provider.dart';
import 'package:app/features/sales/presentation/providers/sale_draft_provider.dart';
import 'package:app/features/sales/presentation/screens/sale_step3_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/real_fonts.dart';

class _RecordingRegisterSale implements RegisterSaleUseCase {
  final movements = <List<ContainerMovement>?>[];

  @override
  Future<void> execute(
    Sale sale, {
    Payment? payment,
    List<ContainerMovement>? containerMovements,
    int debtAmount = 0,
  }) async {
    movements.add(containerMovements);
  }
}

const _types = [
  ContainerType(id: 1, code: 'BIDON_20L', label: 'Bidón 20L'),
  ContainerType(id: 5, code: 'FRIO_Y_CALOR', label: 'Dispenser'),
];

/// A cash sale of a bidón and a product in the dispenser's container.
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
          containerType: 'BIDON_20L',
        ),
        quantity: 1,
      ),
      SaleItem(
        product: Product(
          id: 'cooler',
          name: 'Dispenser',
          unitLabel: '',
          price: 1000,
          containerType: 'FRIO_Y_CALOR',
        ),
        quantity: 1,
      ),
    ],
    returnedContainers: const {'BIDON_20L': 1, 'FRIO_Y_CALOR': 1},
    paymentMethod: PaymentMethod.cash,
    cashAmount: 7500,
  );
}

/// Step 3 never takes back the dispenser of the customer's active rental
/// (S12 b).
void main() {
  setUpAll(() async {
    expect(await loadRealFonts(), isTrue);
  });

  testWidgets('the returns dialog hides the rental dispenser and the sale '
      'goes without returning it (S6)', (tester) async {
    final sales = _RecordingRegisterSale();
    await tester.binding.setSurfaceSize(const Size(360, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          rentalDeliveriesEnabledProvider.overrideWithValue(false),
          saleDraftProvider.overrideWith(_PreparedDraft.new),
          registerSaleUseCaseProvider.overrideWithValue(sales),
          customerBalanceProvider.overrideWith((ref, id) => Stream.value(0)),
          customerContainerBalancesProvider.overrideWith(
            (ref, id) => Stream.value(const [
              CustomerContainerBalance(
                customerId: 'c-1',
                containerType: 'BIDON_20L',
                quantity: 3,
              ),
              CustomerContainerBalance(
                customerId: 'c-1',
                containerType: 'FRIO_Y_CALOR',
                quantity: 1,
              ),
            ]),
          ),
          containerTypesProvider.overrideWith((ref) => Stream.value(_types)),
          customerLentContainerTypesProvider.overrideWith(
            (ref, id) => Stream.value(const {'FRIO_Y_CALOR'}),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SaleStep3Screen(),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
    await tester.pumpAndSettle();
    expect(find.text('Retorno de Envases'), findsOneWidget);
    final dialog = find.byType(AlertDialog);
    expect(find.descendant(of: dialog, matching: find.text('Bidón 20L')), findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('Dispenser')), findsNothing);
    expect(find.text(lockedReturnHint), findsNothing);
    // S5: every count starts at 0; the driver takes one jug back.
    await tester.tap(find.byTooltip('Sumar').first);
    await tester.pump();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Confirmar'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final returned = {
      for (final m in sales.movements.single!)
        m.containerType: m.returnedQuantity,
    };
    expect(returned['BIDON_20L'], 1);
    expect(returned['FRIO_Y_CALOR'] ?? 0, 0);
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });
}
