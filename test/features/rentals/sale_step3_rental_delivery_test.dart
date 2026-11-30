import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/inventory/domain/models/customer_container_balance.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/rentals/domain/models/rental_delivery.dart';
import 'package:app/features/rentals/domain/usecases/register_rental_delivery.usecase.dart';
import 'package:app/features/rentals/presentation/providers/rental_delivery_providers.dart';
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

import '../../support/container_types.dart';
import '../../support/real_fonts.dart';

class _RecordingRegisterSale implements RegisterSaleUseCase {
  final sales = <Sale>[];

  @override
  Future<void> execute(
    Sale sale, {
    Payment? payment,
    List<ContainerMovement>? containerMovements,
    int debtAmount = 0,
  }) async {
    sales.add(sale);
  }
}

class _RecordingRegisterDelivery implements RegisterRentalDeliveryUseCase {
  final deliveries = <RentalDelivery>[];

  @override
  Future<void> execute(
    RentalDelivery delivery, {
    List<ContainerMovement>? containerMovements,
  }) async {
    deliveries.add(delivery);
  }
}

/// 3 Bidón 20L for a customer with [units] units in favor, no method chosen.
class _PreparedDraft extends SaleDraft {
  _PreparedDraft(this.units);

  final int units;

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
    unitsInFavor: {'water': units},
  );
}

/// Step 3 of a draft fully paid with units in favor (S1).
void main() {
  setUpAll(() async {
    expect(await loadRealFonts(), isTrue);
  });

  late _RecordingRegisterSale sales;
  late _RecordingRegisterDelivery deliveries;

  Future<void> pumpScreen(
    WidgetTester tester, {
    required bool deliveriesOn,
    int units = 3,
  }) async {
    sales = _RecordingRegisterSale();
    deliveries = _RecordingRegisterDelivery();
    await tester.binding.setSurfaceSize(const Size(360, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          rentalDeliveriesEnabledProvider.overrideWithValue(deliveriesOn),
          saleDraftProvider.overrideWith(() => _PreparedDraft(units)),
          registerSaleUseCaseProvider.overrideWithValue(sales),
          registerRentalDeliveryUseCaseProvider.overrideWithValue(deliveries),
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

  final confirmButton = find.widgetWithText(FilledButton, 'Confirmar');
  final registerDeliveryButton = find.widgetWithText(
    FilledButton,
    'Registrar entrega',
  );

  testWidgets('a rental delivery asks for no payment method and confirms '
      'without one with "Registrar entrega"', (tester) async {
    await pumpScreen(tester, deliveriesOn: true);

    expect(find.text('Entrega de alquiler'), findsOneWidget);
    expect(
      find.text('Se entregan con las unidades a favor, sin cobro'),
      findsOneWidget,
    );
    expect(find.text('Forma de pago'), findsNothing);
    expect(find.text('Efectivo'), findsNothing);
    expect(find.text('A cobrar'), findsNothing);
    expect(confirmButton, findsNothing);
    expect(
      tester.widget<FilledButton>(registerDeliveryButton).onPressed,
      isNotNull,
    );

    await tester.tap(registerDeliveryButton);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1000));

    expect(sales.sales, isEmpty);
    expect(deliveries.deliveries.single.lines.single.quantity, 3);
    expect(find.text('Entrega registrada'), findsOneWidget);
    expect(find.byType(SaleStep3Screen), findsNothing);

    await tester.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('the order card of a rental delivery shows "a favor" instead of '
      '\$0 next to each line', (tester) async {
    await pumpScreen(tester, deliveriesOn: true);

    final card = find.byType(SaleStep3ClientCard);
    expect(
      find.descendant(of: card, matching: find.text('3× Bidón 20L')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('a favor')),
      findsOneWidget,
    );
    expect(find.descendant(of: card, matching: find.text('\$0')), findsNothing);
  });

  testWidgets('with rental deliveries off the order card keeps the \$0 of a '
      'fully prepaid line', (tester) async {
    await pumpScreen(tester, deliveriesOn: false);

    final card = find.byType(SaleStep3ClientCard);
    expect(
      find.descendant(
        of: card,
        matching: find.text('3× Bidón 20L (3 a favor)'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('\$0')),
      findsOneWidget,
    );
  });

  testWidgets('with some units charged the payment grid stays and Confirmar '
      'waits for a method', (tester) async {
    await pumpScreen(tester, deliveriesOn: true, units: 2);

    expect(find.text('Registrar Cobro'), findsOneWidget);
    expect(find.text('Forma de pago'), findsOneWidget);
    expect(find.text('Entrega de alquiler'), findsNothing);
    expect(tester.widget<FilledButton>(confirmButton).onPressed, isNull);
  });

  testWidgets('with rental deliveries off a fully prepaid draft is still a '
      'sale that needs a method', (tester) async {
    await pumpScreen(tester, deliveriesOn: false);

    expect(find.text('Registrar Cobro'), findsOneWidget);
    expect(find.text('Forma de pago'), findsOneWidget);
    expect(find.text('Entrega de alquiler'), findsNothing);
    expect(tester.widget<FilledButton>(confirmButton).onPressed, isNull);
  });
}
