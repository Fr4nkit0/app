import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/presentation/widgets/start_rental_sheet.dart';
import 'package:app/features/inventory/domain/models/truck_containers.dart';

/// The containers the customer hands back when the rental starts (S6 a),
/// and the first fee paid now or left as debt (S6 b, S9).
void main() {
  const offer = RentalOffer(
    productId: 'rental',
    productName: 'Alquiler',
    containerType: 'FRIO_Y_CALOR',
    includedProductId: 'water',
    includedProductName: 'Bidón 20L',
    includedContainerType: 'BIDON_20L',
    includedQuantity: 4,
  );
  const types = [
    ContainerType(id: 1, code: 'BIDON_20L', label: 'Bidón 20L'),
    ContainerType(id: 2, code: 'SIFON', label: 'Sifón'),
    ContainerType(id: 3, code: ContainerType.skeletonCode, label: 'Esqueleto'),
    ContainerType(id: 5, code: 'FRIO_Y_CALOR', label: 'Dispenser'),
  ];

  Future<StartRentalChoice? Function()> pumpSheet(
    WidgetTester tester, {
    required Map<String, int> custody,
    Map<String, int> fees = const {},
  }) async {
    StartRentalChoice? choice;
    var closed = false;
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  choice = await showStartRentalSheet(
                    context,
                    offers: const [offer],
                    containerTypes: types,
                    custody: custody,
                    fees: fees,
                    // Dispensers loaded on today's truck (S12, L8).
                    truck: const {
                      'FRIO_Y_CALOR': TruckContainers(
                        loaded: 20,
                        remaining: 20,
                        hasActivity: true,
                      ),
                    },
                  );
                  closed = true;
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    return () {
      expect(closed, isTrue);
      return choice;
    };
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pump();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  String count(WidgetTester tester, String code) => tester
      .widget<Text>(find.byKey(StartRentalSheet.returnCountKey(code)))
      .data!;

  testWidgets('lists only the bidón the rental lends, from 0 up to the '
      'custody; other held types are not offered', (tester) async {
    final result = await pumpSheet(
      tester,
      custody: const {
        'FRIO_Y_CALOR': 1,
        'BIDON_20L': 2,
        'SIFON': 3,
        ContainerType.skeletonCode: 1,
      },
    );
    await open(tester);

    expect(find.text('Envases que devuelve'), findsOneWidget);
    for (final code in ['SIFON', 'FRIO_Y_CALOR', ContainerType.skeletonCode]) {
      expect(find.byKey(StartRentalSheet.returnCountKey(code)), findsNothing);
    }
    expect(count(tester, 'BIDON_20L'), '0');

    final more = find.byKey(StartRentalSheet.returnMoreKey('BIDON_20L'));
    for (var i = 0; i < 3; i++) {
      await tester.tap(more, warnIfMissed: false);
      await tester.pump();
    }
    expect(count(tester, 'BIDON_20L'), '2');
    expect(tester.widget<IconButton>(more).onPressed, isNull);

    final fewer = find.byKey(StartRentalSheet.returnFewerKey('BIDON_20L'));
    await tester.tap(fewer);
    await tester.pump();
    expect(count(tester, 'BIDON_20L'), '1');

    await tester.tap(find.byKey(StartRentalSheet.confirmKey));
    await tester.pumpAndSettle();
    final choice = result();
    expect(choice!.returns, {'BIDON_20L': 1});
    expect(choice.bidones, 4);
    // Holds a dispenser already: none goes (S12 a).
    expect(choice.dispensersDelivered, 0);
  });

  testWidgets('without custody the section is hidden and nothing is '
      'returned', (tester) async {
    final result = await pumpSheet(tester, custody: const {'BIDON_20L': 0});
    await open(tester);

    expect(find.text('Envases que devuelve'), findsNothing);
    expect(
      find.byKey(StartRentalSheet.returnCountKey('BIDON_20L')),
      findsNothing,
    );

    await tester.tap(find.byKey(StartRentalSheet.confirmKey));
    await tester.pumpAndSettle();
    expect(result()!.returns, isEmpty);
  });

  group('the first fee (S6 b, S9)', () {
    const fees = {'rental': 43000};

    FilledButton confirm(WidgetTester tester) =>
        tester.widget<FilledButton>(find.byKey(StartRentalSheet.confirmKey));

    Future<void> tapKey(WidgetTester tester, Key key) async {
      await tester.ensureVisible(find.byKey(key));
      await tester.tap(find.byKey(key));
      await tester.pumpAndSettle();
    }

    testWidgets('shows the fee and requires paying now or leaving it as '
        'debt', (tester) async {
      final result = await pumpSheet(tester, custody: const {}, fees: fees);
      await open(tester);

      expect(find.text('Primera cuota: \$43.000'), findsOneWidget);
      expect(
        find.text(
          'La primera cuota la carga el sistema y aparece en la cuenta al '
          'sincronizar.',
        ),
        findsNothing,
      );
      expect(find.text('Paga la cuota ahora'), findsOneWidget);
      expect(find.text('Queda como deuda'), findsOneWidget);
      expect(confirm(tester).onPressed, isNull);

      await tapKey(tester, StartRentalSheet.debtKey);
      expect(confirm(tester).onPressed, isNotNull);
      await tapKey(tester, StartRentalSheet.confirmKey);
      final choice = result()!;
      expect(choice.feePayment, isNull);
      expect(choice.productId, 'rental');
    });

    testWidgets('paying now asks the method; cash pays the whole fee', (
      tester,
    ) async {
      final result = await pumpSheet(tester, custody: const {}, fees: fees);
      await open(tester);

      await tapKey(tester, StartRentalSheet.payNowKey);
      expect(confirm(tester).onPressed, isNull);
      expect(find.text('Efectivo'), findsOneWidget);
      expect(find.text('Transferencia'), findsOneWidget);
      expect(find.text('Mixto'), findsOneWidget);

      await tapKey(tester, StartRentalSheet.methodKey(PaymentMethod.cash));
      expect(confirm(tester).onPressed, isNotNull);
      await tapKey(tester, StartRentalSheet.confirmKey);
      expect(result()!.feePayment, const PaymentSplit(cash: 43000));
    });

    testWidgets('transfer pays the whole fee', (tester) async {
      final result = await pumpSheet(tester, custody: const {}, fees: fees);
      await open(tester);

      await tapKey(tester, StartRentalSheet.payNowKey);
      await tapKey(tester, StartRentalSheet.methodKey(PaymentMethod.transfer));
      await tapKey(tester, StartRentalSheet.confirmKey);
      expect(result()!.feePayment, const PaymentSplit(transfer: 43000));
    });

    testWidgets('mixed needs a cash and a transfer part adding up to the '
        'fee', (tester) async {
      final result = await pumpSheet(tester, custody: const {}, fees: fees);
      await open(tester);

      await tapKey(tester, StartRentalSheet.payNowKey);
      await tapKey(tester, StartRentalSheet.methodKey(PaymentMethod.mixed));
      expect(confirm(tester).onPressed, isNull);

      await tester.enterText(find.byKey(StartRentalSheet.cashKey), '20000');
      await tester.pump();
      expect(confirm(tester).onPressed, isNull);
      expect(find.text('Restante: \$23.000'), findsOneWidget);

      await tester.enterText(find.byKey(StartRentalSheet.transferKey), '30000');
      await tester.pump();
      expect(confirm(tester).onPressed, isNull);
      expect(find.text('Excede el monto'), findsOneWidget);

      await tester.enterText(find.byKey(StartRentalSheet.transferKey), '23000');
      await tester.pump();
      expect(find.text('Cubierto'), findsOneWidget);
      expect(confirm(tester).onPressed, isNotNull);

      await tapKey(tester, StartRentalSheet.confirmKey);
      expect(
        result()!.feePayment,
        const PaymentSplit(cash: 20000, transfer: 23000),
      );
    });

    String amountText(WidgetTester tester) => tester
        .widget<TextField>(
          find.descendant(
            of: find.byKey(StartRentalSheet.amountKey),
            matching: find.byType(TextField),
          ),
        )
        .controller!
        .text;

    Future<void> enterAmount(WidgetTester tester, String text) async {
      await tester.ensureVisible(find.byKey(StartRentalSheet.amountKey));
      await tester.enterText(find.byKey(StartRentalSheet.amountKey), text);
      await tester.pump();
    }

    testWidgets('paying now the amount is editable and starts at the whole '
        'fee (S4)', (tester) async {
      await pumpSheet(tester, custody: const {}, fees: fees);
      await open(tester);

      expect(find.byKey(StartRentalSheet.amountKey), findsNothing);
      await tapKey(tester, StartRentalSheet.payNowKey);

      expect(find.text('Monto que paga'), findsOneWidget);
      expect(amountText(tester), '43.000');
      expect(find.textContaining('Queda debiendo'), findsNothing);
    });

    testWidgets('a partial amount in cash shows what is left and pays that '
        'amount (S4)', (tester) async {
      final result = await pumpSheet(tester, custody: const {}, fees: fees);
      await open(tester);

      await tapKey(tester, StartRentalSheet.payNowKey);
      await tapKey(tester, StartRentalSheet.methodKey(PaymentMethod.cash));
      await enterAmount(tester, '40000');

      expect(find.text('Queda debiendo \$3.000'), findsOneWidget);
      expect(confirm(tester).onPressed, isNotNull);
      await tapKey(tester, StartRentalSheet.confirmKey);
      expect(result()!.feePayment, const PaymentSplit(cash: 40000));
    });

    testWidgets('a partial amount by transfer pays that amount', (
      tester,
    ) async {
      final result = await pumpSheet(tester, custody: const {}, fees: fees);
      await open(tester);

      await tapKey(tester, StartRentalSheet.payNowKey);
      await enterAmount(tester, '10000');
      await tapKey(tester, StartRentalSheet.methodKey(PaymentMethod.transfer));

      expect(amountText(tester), '10.000');
      expect(find.text('Queda debiendo \$33.000'), findsOneWidget);
      await tapKey(tester, StartRentalSheet.confirmKey);
      expect(result()!.feePayment, const PaymentSplit(transfer: 10000));
    });

    testWidgets('an amount over the fee, of 0 or empty cannot be confirmed', (
      tester,
    ) async {
      await pumpSheet(tester, custody: const {}, fees: fees);
      await open(tester);

      await tapKey(tester, StartRentalSheet.payNowKey);
      await tapKey(tester, StartRentalSheet.methodKey(PaymentMethod.cash));

      await enterAmount(tester, '43001');
      expect(find.text('Excede la cuota'), findsOneWidget);
      expect(confirm(tester).onPressed, isNull);

      await enterAmount(tester, '0');
      expect(confirm(tester).onPressed, isNull);

      await enterAmount(tester, '');
      expect(confirm(tester).onPressed, isNull);

      await enterAmount(tester, '43000');
      expect(find.textContaining('Queda debiendo'), findsNothing);
      expect(find.text('Excede la cuota'), findsNothing);
      expect(confirm(tester).onPressed, isNotNull);
    });

    testWidgets('mixed parts add up to the partial amount', (tester) async {
      final result = await pumpSheet(tester, custody: const {}, fees: fees);
      await open(tester);

      await tapKey(tester, StartRentalSheet.payNowKey);
      await enterAmount(tester, '40000');
      await tapKey(tester, StartRentalSheet.methodKey(PaymentMethod.mixed));

      await tester.enterText(find.byKey(StartRentalSheet.cashKey), '25000');
      await tester.pump();
      expect(find.text('Restante: \$15.000'), findsOneWidget);
      expect(confirm(tester).onPressed, isNull);

      await tester.enterText(find.byKey(StartRentalSheet.transferKey), '18000');
      await tester.pump();
      expect(find.text('Excede el monto'), findsOneWidget);
      expect(confirm(tester).onPressed, isNull);

      await tester.enterText(find.byKey(StartRentalSheet.transferKey), '15000');
      await tester.pump();
      expect(find.text('Cubierto'), findsOneWidget);
      expect(find.text('Queda debiendo \$3.000'), findsOneWidget);
      expect(confirm(tester).onPressed, isNotNull);

      await tapKey(tester, StartRentalSheet.confirmKey);
      expect(
        result()!.feePayment,
        const PaymentSplit(cash: 25000, transfer: 15000),
      );
    });

    testWidgets('going back to debt drops the payment', (tester) async {
      final result = await pumpSheet(tester, custody: const {}, fees: fees);
      await open(tester);

      await tapKey(tester, StartRentalSheet.payNowKey);
      await tapKey(tester, StartRentalSheet.methodKey(PaymentMethod.cash));
      await tapKey(tester, StartRentalSheet.debtKey);
      expect(find.text('Efectivo'), findsNothing);
      await tapKey(tester, StartRentalSheet.confirmKey);
      expect(result()!.feePayment, isNull);
    });

    testWidgets('without a fee the pay-now option is hidden and the system '
        'charges it', (tester) async {
      final result = await pumpSheet(tester, custody: const {});
      await open(tester);

      expect(find.textContaining('Primera cuota'), findsNothing);
      expect(find.text('Paga la cuota ahora'), findsNothing);
      expect(find.text('Queda como deuda'), findsNothing);
      expect(
        find.text(
          'La primera cuota la carga el sistema y aparece en la cuenta al '
          'sincronizar.',
        ),
        findsOneWidget,
      );
      expect(confirm(tester).onPressed, isNotNull);
      await tapKey(tester, StartRentalSheet.confirmKey);
      expect(result()!.feePayment, isNull);
    });
  });
}
