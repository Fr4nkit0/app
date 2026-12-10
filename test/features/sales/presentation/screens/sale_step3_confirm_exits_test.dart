import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/inventory/domain/models/customer_container_balance.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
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

class _RecordingRegisterSale implements RegisterSaleUseCase {
  final calls = <({Sale sale, int debtAmount})>[];
  List<ContainerMovement>? movements;

  @override
  Future<void> execute(
    Sale sale, {
    Payment? payment,
    List<ContainerMovement>? containerMovements,
    int debtAmount = 0,
  }) async {
    movements = containerMovements;
    calls.add((sale: sale, debtAmount: debtAmount));
  }
}

class _PreparedDraft extends SaleDraft {
  _PreparedDraft(this._method, this._containerType);

  final PaymentMethod _method;
  final String? _containerType;

  // One jug of 6500.
  @override
  SaleDraftState build() => SaleDraftState(
    customer: Customer(
      id: 'c-1',
      name: 'Kiosco Norte',
      addresses: const [],
      preferences: const [],
    ),
    items: [
      SaleItem(
        product: Product(
          id: 'p-1',
          name: 'Bidón 20L',
          unitLabel: 'bidón',
          price: 6500,
          containerType: _containerType,
        ),
        quantity: 1,
      ),
    ],
    returnedContainers: {?_containerType: 1},
    paymentMethod: _method,
  );
}

/// Partial payment in sale step 3 (S2, S3, S4) on a 360dp phone.
void main() {
  setUpAll(() async {
    expect(
      await loadRealFonts(),
      isTrue,
      reason: 'Roboto was not found in the Flutter SDK cache',
    );
  });

  late _RecordingRegisterSale useCase;

  Future<void> pumpScreen(
    WidgetTester tester, {
    required PaymentMethod method,
    int debt = 0,
    String? containerType,
    List<CustomerContainerBalance> custody = const [],
  }) async {
    useCase = _RecordingRegisterSale();
    // A fresh tree for every pump, also within one test.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          saleDraftProvider.overrideWith(
            () => _PreparedDraft(method, containerType),
          ),
          registerSaleUseCaseProvider.overrideWithValue(useCase),
          customerBalanceProvider.overrideWith((ref, id) => Stream.value(debt)),
          customerContainerBalancesProvider.overrideWith(
            (ref, id) => Stream.value(custody),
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

  final collectedField = find.widgetWithText(TextField, 'Monto recibido');
  final confirmButton = find.widgetWithText(FilledButton, 'Confirmar');

  Finder inDialog(Finder finder) =>
      find.descendant(of: find.byType(AlertDialog), matching: finder);

  bool confirmEnabled(WidgetTester tester) =>
      tester.widget<FilledButton>(confirmButton.first).onPressed != null;

  Future<void> tapConfirm(WidgetTester tester) async {
    await tester.ensureVisible(confirmButton);
    await tester.tap(confirmButton);
    await tester.pumpAndSettle();
  }

  const custody = [
    CustomerContainerBalance(
      customerId: 'c-1',
      containerType: 'BIDON_20L',
      quantity: 5,
    ),
  ];

  testWidgets('PROBE credit question backed out unlocks; second confirm '
      'commits once', (tester) async {
    await pumpScreen(tester, method: PaymentMethod.cash);
    await tester.enterText(collectedField, '10000');
    await tester.pump();
    await tapConfirm(tester);
    expect(find.text('¿Dejar saldo a favor?'), findsOneWidget);
    await tester.tap(inDialog(find.text('Corregir monto')));
    await tester.pumpAndSettle();
    expect(useCase.calls, isEmpty);
    expect(confirmEnabled(tester), isTrue);
    await tapConfirm(tester);
    expect(find.text('¿Dejar saldo a favor?'), findsOneWidget);
    await tester.tap(inDialog(find.text('Dejar a favor')));
    await tester.pumpAndSettle(const Duration(seconds: 4));
    expect(useCase.calls, hasLength(1));
  });

  testWidgets('PROBE credit question dismissed by the barrier unlocks', (
    tester,
  ) async {
    await pumpScreen(tester, method: PaymentMethod.cash);
    await tester.enterText(collectedField, '10000');
    await tester.pump();
    await tapConfirm(tester);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(useCase.calls, isEmpty);
    expect(confirmEnabled(tester), isTrue);
  });

  testWidgets('PROBE partial cancelled unlocks; second confirm once', (
    tester,
  ) async {
    await pumpScreen(tester, method: PaymentMethod.cash);
    await tester.enterText(collectedField, '6000');
    await tester.pump();
    await tapConfirm(tester);
    await tester.tap(inDialog(find.text('Cancelar')));
    await tester.pumpAndSettle();
    expect(confirmEnabled(tester), isTrue);
    expect(useCase.calls, isEmpty);
    await tapConfirm(tester);
    await tester.tap(inDialog(find.text('Confirmar')));
    await tester.pumpAndSettle(const Duration(seconds: 4));
    expect(useCase.calls, hasLength(1));
    expect(useCase.calls.single.sale.settlement.cash, 6000);
  });

  testWidgets('PROBE partial + custody: system back on the returns dialog '
      'unlocks; then both questions and one commit with the returns', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      method: PaymentMethod.cash,
      containerType: 'BIDON_20L',
      custody: custody,
    );
    await tester.enterText(collectedField, '6000');
    await tester.pump();
    await tapConfirm(tester);
    await tester.tap(inDialog(find.text('Confirmar')));
    await tester.pumpAndSettle();
    expect(find.text('Retorno de Envases'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Retorno de Envases'), findsNothing);
    expect(find.byType(SaleStep3Screen), findsOneWidget);
    expect(useCase.calls, isEmpty);
    expect(confirmEnabled(tester), isTrue);

    await tapConfirm(tester);
    await tester.tap(inDialog(find.text('Confirmar')));
    await tester.pumpAndSettle();
    // S5: the return starts at 0.
    await tester.tap(inDialog(find.widgetWithText(FilledButton, 'Confirmar')));
    await tester.pumpAndSettle(const Duration(seconds: 4));
    expect(useCase.calls, hasLength(1));
    expect(useCase.movements!.single.returnedQuantity, 0);
    expect(useCase.movements!.single.deliveredQuantity, 1);
  });

  testWidgets('PROBE credit applied (customer holds credit) commits once '
      'without questions', (tester) async {
    await pumpScreen(tester, method: PaymentMethod.cash, debt: -2000);
    await tapConfirm(tester);
    await tester.pumpAndSettle(const Duration(seconds: 4));
    expect(useCase.calls, hasLength(1));
  });

  testWidgets('PROBE fiado (credit method) commits once', (tester) async {
    await pumpScreen(tester, method: PaymentMethod.credit);
    await tapConfirm(tester);
    await tester.tap(find.text('Anotar fiado'));
    await tester.pumpAndSettle(const Duration(seconds: 4));
    expect(useCase.calls, hasLength(1));
  });

  testWidgets('PROBE transfer and mixed commit once', (tester) async {
    await pumpScreen(tester, method: PaymentMethod.transfer);
    await tapConfirm(tester);
    await tester.pumpAndSettle(const Duration(seconds: 4));
    expect(useCase.calls, hasLength(1));

    await pumpScreen(tester, method: PaymentMethod.mixed);
    await tester.enterText(find.widgetWithText(TextField, 'Efectivo'), '4000');
    await tester.enterText(
      find.widgetWithText(TextField, 'Transferencia'),
      '2500',
    );
    await tester.pump();
    await tapConfirm(tester);
    await tester.pumpAndSettle(const Duration(seconds: 4));
    expect(useCase.calls, hasLength(1));
  });

  testWidgets('PROBE skeleton delivered with custody asks returns and '
      'commits once', (tester) async {
    await pumpScreen(
      tester,
      method: PaymentMethod.cash,
      containerType: 'SIFON_2L',
      custody: const [
        CustomerContainerBalance(
          customerId: 'c-1',
          containerType: 'SIFON_2L',
          quantity: 1,
        ),
      ],
    );
    await tapConfirm(tester);
    expect(find.text('Retorno de Envases'), findsOneWidget);
    await tester.tap(inDialog(find.byTooltip('Sumar')));
    await tester.pump();
    await tester.tap(inDialog(find.widgetWithText(FilledButton, 'Confirmar')));
    await tester.pumpAndSettle(const Duration(seconds: 4));
    expect(useCase.calls, hasLength(1));
    expect(useCase.movements!.single.returnedQuantity, 1);
  });
}
