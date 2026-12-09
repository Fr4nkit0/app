import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/presentation/widgets/transfer_date_field.dart';
import 'package:app/features/products/domain/models/product.dart';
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

import '../../../../support/container_types.dart';
import '../../../../support/real_fonts.dart';

/// S1 (#15): "Fecha de la transferencia" in step 3 of a sale.
final _today = DateTime(2026, 12, 4, 10, 15);

class _FakeRegisterSale implements RegisterSaleUseCase {
  Sale? sale;

  @override
  Future<void> execute(
    Sale sale, {
    Payment? payment,
    List<ContainerMovement>? containerMovements,
    int debtAmount = 0,
  }) async {
    this.sale = sale;
  }
}

class _PreparedDraft extends SaleDraft {
  _PreparedDraft(this.method);

  final PaymentMethod method;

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
          id: 'p-1',
          name: 'Agua 20L',
          unitLabel: 'bidón',
          price: 1500,
        ),
        quantity: 2,
      ),
    ],
    paymentMethod: method,
  );
}

void main() {
  setUpAll(() async {
    expect(
      await loadRealFonts(),
      isTrue,
      reason: 'Roboto was not found in the Flutter SDK cache',
    );
  });

  late _FakeRegisterSale fake;

  Future<void> pumpScreen(
    WidgetTester tester, {
    required PaymentMethod method,
    required bool enabled,
  }) async {
    fake = _FakeRegisterSale();
    await tester.binding.setSurfaceSize(const Size(400, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          saleDraftProvider.overrideWith(() => _PreparedDraft(method)),
          registerSaleUseCaseProvider.overrideWithValue(fake),
          transferDateEnabledProvider.overrideWithValue(enabled),
          clockProvider.overrideWithValue(() => _today),
          customerContainerBalancesProvider.overrideWith(
            (ref, id) => Stream.value(const []),
          ),
          containerTypesProvider.overrideWith(
            (ref) => Stream.value(catalogContainerTypes),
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
  }

  final field = find.byKey(TransferDateField.fieldKey);

  Future<void> confirm(WidgetTester tester) async {
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Confirmar'));
    await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
    await tester.pump();
    await tester.pumpAndSettle(const Duration(seconds: 4));
  }

  testWidgets('a transfer sale shows the field set to today; the chosen day '
      'goes with the sale', (tester) async {
    await pumpScreen(tester, method: PaymentMethod.transfer, enabled: true);

    expect(field, findsOneWidget);
    expect(find.text('Fecha de la transferencia'), findsOneWidget);
    expect(
      find.descendant(of: field, matching: find.text('04/12/2026')),
      findsOneWidget,
    );

    await tester.ensureVisible(field);
    await tester.tap(field);
    await tester.pumpAndSettle();
    final picker = tester.widget<DatePickerDialog>(
      find.byType(DatePickerDialog),
    );
    expect(picker.firstDate, DateTime(2026, 11, 4));
    expect(picker.lastDate, DateTime(2026, 12, 4));
    await tester.tap(
      find.descendant(
        of: find.byType(DatePickerDialog),
        matching: find.text('2'),
      ),
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: field, matching: find.text('02/12/2026')),
      findsOneWidget,
    );

    await confirm(tester);
    expect(fake.sale!.transferDate, DateTime(2026, 12, 2));
  });

  testWidgets('a transfer sale left at today goes with today', (tester) async {
    await pumpScreen(tester, method: PaymentMethod.transfer, enabled: true);

    await confirm(tester);
    expect(fake.sale!.transferDate, DateTime(2026, 12, 4));
  });

  testWidgets('a mixed sale shows the field', (tester) async {
    await pumpScreen(tester, method: PaymentMethod.mixed, enabled: true);

    expect(field, findsOneWidget);
  });

  testWidgets('a cash sale hides the field and carries no date', (
    tester,
  ) async {
    await pumpScreen(tester, method: PaymentMethod.cash, enabled: true);

    expect(field, findsNothing);
    await confirm(tester);
    expect(fake.sale!.transferDate, null);
  });

  testWidgets('flag off: a transfer sale shows no field and carries no '
      'date', (tester) async {
    await pumpScreen(tester, method: PaymentMethod.transfer, enabled: false);

    expect(field, findsNothing);
    expect(find.text('Fecha de la transferencia'), findsNothing);
    await confirm(tester);
    expect(fake.sale!.transferDate, null);
  });
}
