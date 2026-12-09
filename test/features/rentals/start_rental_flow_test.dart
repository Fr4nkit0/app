import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/domain/usecases/start_rental.usecase.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/rentals/presentation/start_rental.dart';
import 'package:app/features/rentals/presentation/widgets/start_rental_sheet.dart';
import 'package:app/features/inventory/domain/models/truck_containers.dart';

class _FakeStartRental implements StartRentalUseCase {
  _FakeStartRental(this.result);

  final RentalStartResult result;
  final completer = Completer<void>();
  int calls = 0;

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
    calls++;
    await completer.future;
    return result;
  }

  @override
  Future<int?> firstFee(String customerId, String productId) async => null;
}

/// Test-only host: the "Dar de alta el alquiler" button wired to
/// [startRental], as the profile and the visit wire it.
class _StartRentalHost extends ConsumerWidget {
  const _StartRentalHost({required this.customer, required this.offers});

  final Customer customer;
  final List<RentalOffer> offers;

  @override
  Widget build(BuildContext context, WidgetRef ref) => StartRentalButton(
    onPressed: () =>
        startRental(context, ref, customer: customer, offers: offers),
  );
}

/// Starting a rental once per tap and saying what it left (S10).
void main() {
  group('rentalStartedMessage', () {
    test('says the bidones left and the ones that stay in favor', () {
      expect(
        rentalStartedMessage((bidonesLeft: 2, unitsInFavor: 2)),
        'Alquiler dado de alta. Dejaste 2 bidones; quedan 2 a favor.',
      );
    });

    test('in singular for 1', () {
      expect(
        rentalStartedMessage((bidonesLeft: 1, unitsInFavor: 1)),
        'Alquiler dado de alta. Dejaste 1 bidón; queda 1 a favor.',
      );
    });

    test('without the bidones part when none were left', () {
      expect(
        rentalStartedMessage((bidonesLeft: 0, unitsInFavor: 4)),
        'Alquiler dado de alta. Quedan 4 a favor.',
      );
    });

    test('without the in-favor part when none stay', () {
      expect(
        rentalStartedMessage((bidonesLeft: 4, unitsInFavor: 0)),
        'Alquiler dado de alta. Dejaste 4 bidones.',
      );
    });

    test('just the start when nothing was left nor stays', () {
      expect(
        rentalStartedMessage((bidonesLeft: 0, unitsInFavor: 0)),
        'Alquiler dado de alta',
      );
    });
  });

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
  late StreamController<List<ContainerType>> catalog;

  Future<void> pump(WidgetTester tester, RentalStartResult result) async {
    fake = _FakeStartRental(result);
    // The catalog answers when the test says, as a slow device read would.
    catalog = StreamController<List<ContainerType>>();
    addTearDown(() {
      catalog.close();
    });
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
          customerActiveRentalsProvider.overrideWith(
            (ref, id) => Stream.value(const []),
          ),
          rentalOffersProvider.overrideWith(
            (ref) => Stream.value(const [offer]),
          ),
          containerTypesProvider.overrideWith((ref) => catalog.stream),
          customerContainerBalancesProvider.overrideWith(
            (ref, id) => Stream.value(const []),
          ),
          // No known fee: nothing to choose before confirming.
          rentalFirstFeeProvider.overrideWith((ref, key) async => null),
          startRentalUseCaseProvider.overrideWithValue(fake),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: _StartRentalHost(customer: customer, offers: const [offer]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final action = find.widgetWithText(OutlinedButton, 'Dar de alta el alquiler');

  testWidgets('a second tap while the sheet is still loading opens one '
      'sheet', (tester) async {
    await pump(tester, (bidonesLeft: 4, unitsInFavor: 0));

    await tester.tap(action);
    await tester.pump();
    await tester.tap(action);
    await tester.pump();
    catalog.add(const []);
    await tester.pumpAndSettle();

    expect(find.byType(StartRentalSheet, skipOffstage: false), findsOneWidget);
  });

  testWidgets('a double tap on "Dar de alta" starts the rental once and '
      'the toast says what it left; then a new start can open', (tester) async {
    await pump(tester, (bidonesLeft: 2, unitsInFavor: 2));
    catalog.add(const []);

    await tester.tap(action);
    await tester.pumpAndSettle();
    final confirm = find.byKey(StartRentalSheet.confirmKey);
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.tap(confirm, warnIfMissed: false);
    await tester.pump();
    // While the start runs another tap opens nothing.
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.byType(StartRentalSheet), findsNothing);

    fake.completer.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(fake.calls, 1);
    expect(
      find.text('Alquiler dado de alta. Dejaste 2 bidones; quedan 2 a favor.'),
      findsOneWidget,
    );
    await tester.pumpAndSettle(const Duration(seconds: 4));

    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.byType(StartRentalSheet), findsOneWidget);
  });
}
