import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/domain/usecases/start_rental.usecase.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/rentals/presentation/start_rental.dart';
import 'package:app/features/rentals/presentation/widgets/start_rental_sheet.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/inventory/domain/models/truck_containers.dart';

class _FakeStartRental implements StartRentalUseCase {
  final payments = <PaymentSplit?>[];

  @override
  Future<RentalStartResult> execute({
    required Customer customer,
    required String productId,
    required int dispensersDelivered,
    int quantity = 1,
    required int bidones,
    String? visitId,
    Map<String, int> returns = const {},
    PaymentSplit? feePayment,
  }) async {
    payments.add(feePayment);
    return (bidonesLeft: bidones, unitsInFavor: 0);
  }

  @override
  Future<int?> firstFee(String customerId, String productId) async => 43000;
}

/// "Dar de alta" with the first fee paid now asks before saving, as a debt
/// payment does (S1, S4).
void main() {
  final customer = Customer(
    id: 'cust-1',
    name: 'Bruno Medina',
    addresses: const [],
    preferences: const [],
  );
  const offer = RentalOffer(
    productId: 'rental',
    productName: 'Alquiler dispenser',
    containerType: 'FRIO_Y_CALOR',
    includedProductId: 'water',
    includedProductName: 'Bidón 20L',
    includedQuantity: 4,
  );

  late _FakeStartRental fake;

  Future<void> pump(WidgetTester tester) async {
    fake = _FakeStartRental();
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // Dispensers loaded on today's truck: a start or raise that
          // delivers one needs them (field test 5, S12, L8).
          truckContainersProvider.overrideWith(
            (ref, code) => Stream.value(
              const TruckContainers(
                loaded: 20,
                remaining: 20,
                hasActivity: true,
              ),
            ),
          ),
          containerTypesProvider.overrideWith((ref) => Stream.value(const [])),
          customerContainerBalancesProvider.overrideWith(
            (ref, id) => Stream.value(const []),
          ),
          rentalFirstFeeProvider.overrideWith((ref, key) async => 43000),
          startRentalUseCaseProvider.overrideWithValue(fake),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => StartRentalButton(
                onPressed: () => startRental(
                  context,
                  ref,
                  customer: customer,
                  offers: const [offer],
                  visitId: 'v-1',
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(OutlinedButton, 'Dar de alta el alquiler'),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  /// Pays 40.000 of 43.000 in cash and taps "Dar de alta".
  Future<void> payPartOfTheFee(WidgetTester tester) async {
    await tapKey(tester, StartRentalSheet.payNowKey);
    await tapKey(tester, StartRentalSheet.methodKey(PaymentMethod.cash));
    await tester.ensureVisible(find.byKey(StartRentalSheet.amountKey));
    await tester.enterText(find.byKey(StartRentalSheet.amountKey), '40000');
    await tester.pump();
    await tapKey(tester, StartRentalSheet.confirmKey);
  }

  const question =
      '¿Registrar cobro de \$40.000 en efectivo? Queda debiendo \$3.000.';

  testWidgets('paying now asks with the amount, the method and what is left; '
      'cancel starts nothing', (tester) async {
    await pump(tester);
    await payPartOfTheFee(tester);

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.bySemanticsLabel(question), findsOneWidget);
    expect(fake.payments, isEmpty);

    await tester.tap(find.widgetWithText(TextButton, 'Cancelar'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(fake.payments, isEmpty);
    expect(find.textContaining('Alquiler dado de alta'), findsNothing);
  });

  testWidgets('confirm starts the rental once with the partial payment', (
    tester,
  ) async {
    await pump(tester);
    await payPartOfTheFee(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
    await tester.pumpAndSettle();

    expect(fake.payments, [const PaymentSplit(cash: 40000)]);
    expect(find.textContaining('Alquiler dado de alta'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('leaving the fee as debt asks nothing', (tester) async {
    await pump(tester);
    await tapKey(tester, StartRentalSheet.debtKey);
    await tapKey(tester, StartRentalSheet.confirmKey);

    expect(find.byType(AlertDialog), findsNothing);
    expect(fake.payments, [null]);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });
}
