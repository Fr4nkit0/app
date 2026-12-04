import 'dart:async';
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
  List<ContainerMovement>? movements;
  final gate = Completer<void>();

  @override
  Future<void> execute(
    RentalDelivery delivery, {
    List<ContainerMovement>? containerMovements,
  }) async {
    deliveries.add(delivery);
    movements = containerMovements;
    await gate.future;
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
          containerType: 'BIDON_20L',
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
            (ref, id) => Stream.value(const [
              CustomerContainerBalance(
                customerId: 'c-1',
                containerType: 'BIDON_20L',
                quantity: 5,
              ),
            ]),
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

  final registerDeliveryButton = find.widgetWithText(
    FilledButton,
    'Registrar entrega',
  );

  testWidgets('PROBE rental delivery with custody: double tap opens one '
      'returns dialog, records once with the adjusted returns, locked while '
      'saving', (tester) async {
    await pumpScreen(tester, deliveriesOn: true);
    await tester.tap(registerDeliveryButton);
    await tester.tap(registerDeliveryButton, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Retorno de Envases'), findsOneWidget);
    expect(
      find.textContaining('Se registran con esta entrega.'),
      findsOneWidget,
    );
    // S5: the return starts at 0.
    await tester.tap(find.byTooltip('Sumar'));
    await tester.pump();
    await tester.tap(find.byTooltip('Sumar'));
    await tester.pump();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Confirmar'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(deliveries.deliveries, hasLength(1));
    expect(deliveries.movements!.single.deliveredQuantity, 3);
    expect(deliveries.movements!.single.returnedQuantity, 2);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton).last).onPressed,
      isNull,
    );
    await tester.tap(find.byType(FilledButton).last, warnIfMissed: false);
    await tester.pump();
    expect(deliveries.deliveries, hasLength(1));
    deliveries.gate.complete();
    await tester.pumpAndSettle(const Duration(seconds: 6));
    expect(deliveries.deliveries, hasLength(1));
    expect(sales.sales, isEmpty);
  });
}
