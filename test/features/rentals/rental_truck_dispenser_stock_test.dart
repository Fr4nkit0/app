import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/inventory/domain/models/truck_containers.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/presentation/widgets/change_rental_quantity_sheet.dart';
import 'package:app/features/rentals/presentation/widgets/start_rental_sheet.dart';

/// Rentals available for a rental product are the dispensers on today's
/// truck for its container type (field test 5, S12): starting or raising a
/// rental that delivers N dispensers expects N on the truck, else it warns
/// "Sin dispensers cargados en el camión" (also without a count, L8). The
/// driver can still register it after confirming (S18): the office corrects
/// the load from the web. Delivering none needs nothing.
void main() {
  const message = 'Sin dispensers cargados en el camión';
  const hint = 'La oficina corrige la carga desde la web';
  const dialogTitle = 'Sin dispensers en el camión';
  const offer = RentalOffer(
    productId: 'rental',
    productName: 'Alquiler',
    containerType: 'FRIO_Y_CALOR',
    includedProductId: 'water',
    includedProductName: 'Bidón 20L',
    includedContainerType: 'BIDON_20L',
    includedQuantity: 0,
  );

  TruckContainers truckWith(int remaining) => TruckContainers(
    loaded: remaining,
    remaining: remaining,
    hasActivity: true,
  );

  Future<T? Function()> openSheet<T>(
    WidgetTester tester,
    Future<T?> Function(BuildContext) show,
  ) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    T? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: [MarilinTokens.light]),
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () async => result = await show(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return () => result;
  }

  VoidCallback? onPressedOf(WidgetTester tester, Key key) =>
      tester.widget<FilledButton>(find.byKey(key)).onPressed;

  /// The warning and its hint show, and the confirm stays enabled (S18).
  void expectWarnedButEnabled(WidgetTester tester, Key confirmKey) {
    expect(find.text(message), findsOneWidget);
    expect(find.text(hint), findsOneWidget);
    expect(onPressedOf(tester, confirmKey), isNotNull);
  }

  Future<void> answer(WidgetTester tester, String action) async {
    expect(find.text(dialogTitle), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, action));
    await tester.pumpAndSettle();
  }

  group('the start sheet', () {
    Future<StartRentalChoice? Function()> open(
      WidgetTester tester, {
      Map<String, int> custody = const {},
      Map<String, TruckContainers> truck = const {},
    }) => openSheet(
      tester,
      (context) => showStartRentalSheet(
        context,
        offers: const [offer],
        containerTypes: const [],
        custody: custody,
        fees: const {},
        truck: truck,
      ),
    );

    Future<void> confirm(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(StartRentalSheet.confirmKey));
      await tester.tap(find.byKey(StartRentalSheet.confirmKey));
      await tester.pumpAndSettle();
    }

    testWidgets('no dispenser on the truck while one is delivered: warns, '
        'asks to confirm; "Cancelar" registers nothing (S18)', (tester) async {
      final result = await open(tester, truck: {'FRIO_Y_CALOR': truckWith(0)});

      expectWarnedButEnabled(tester, StartRentalSheet.confirmKey);
      await confirm(tester);
      await answer(tester, 'Cancelar');
      expect(find.text(dialogTitle), findsNothing);
      // The sheet stays open with nothing registered.
      expect(find.byKey(StartRentalSheet.confirmKey), findsOneWidget);
      expect(result(), isNull);
    });

    testWidgets('no dispenser on the truck: "Dar de alta igual" registers '
        'it as a normal confirm (S18)', (tester) async {
      final result = await open(tester, truck: {'FRIO_Y_CALOR': truckWith(0)});

      await confirm(tester);
      await answer(tester, 'Dar de alta igual');
      expect(find.byKey(StartRentalSheet.confirmKey), findsNothing);
      expect(result()!.productId, 'rental');
      expect(result()!.quantity, 1);
      expect(result()!.dispensersDelivered, 1);
    });

    testWidgets('a truck that went below zero warns too', (tester) async {
      await open(tester, truck: {'FRIO_Y_CALOR': truckWith(-1)});

      expectWarnedButEnabled(tester, StartRentalSheet.confirmKey);
    });

    testWidgets('one dispenser on the truck for the one delivered: '
        'allowed without asking', (tester) async {
      final result = await open(tester, truck: {'FRIO_Y_CALOR': truckWith(1)});

      expect(find.text(message), findsNothing);
      await confirm(tester);
      expect(find.text(dialogTitle), findsNothing);
      expect(result()!.dispensersDelivered, 1);
    });

    testWidgets('the customer already holds it: nothing is delivered and '
        'an empty truck does not block', (tester) async {
      final result = await open(
        tester,
        custody: const {'FRIO_Y_CALOR': 1},
        truck: {'FRIO_Y_CALOR': truckWith(0)},
      );

      expect(find.text(message), findsNothing);
      await confirm(tester);
      expect(result()!.dispensersDelivered, 0);
    });

    testWidgets('without a count (no route today) delivering one warns '
        'and asks to confirm (L8, S18)', (tester) async {
      final result = await open(tester);

      expectWarnedButEnabled(tester, StartRentalSheet.confirmKey);
      await confirm(tester);
      await answer(tester, 'Cancelar');
      expect(result(), isNull);
      await confirm(tester);
      await answer(tester, 'Dar de alta igual');
      expect(result()!.dispensersDelivered, 1);
    });

    testWidgets('without a count delivering none is allowed', (tester) async {
      final result = await open(tester, custody: const {'FRIO_Y_CALOR': 1});

      expect(find.text(message), findsNothing);
      await confirm(tester);
      expect(find.text(dialogTitle), findsNothing);
      expect(result()!.dispensersDelivered, 0);
    });

    testWidgets('a count of another container type does not count', (
      tester,
    ) async {
      await open(tester, truck: {'BIDON_20L': truckWith(5)});

      expectWarnedButEnabled(tester, StartRentalSheet.confirmKey);
    });

    testWidgets('more dispensers than the truck carries warn; fewer clear '
        'the warning', (tester) async {
      await openSheet(
        tester,
        (context) => showStartRentalSheet(
          context,
          offers: const [offer],
          containerTypes: const [],
          custody: const {},
          fees: const {},
          truck: {'FRIO_Y_CALOR': truckWith(1)},
          quantityEnabled: true,
        ),
      );

      await tester.tap(find.byKey(StartRentalSheet.quantityMoreKey));
      await tester.pumpAndSettle();
      expectWarnedButEnabled(tester, StartRentalSheet.confirmKey);

      await tester.tap(find.byKey(StartRentalSheet.quantityFewerKey));
      await tester.pumpAndSettle();
      expect(find.text(message), findsNothing);
      expect(onPressedOf(tester, StartRentalSheet.confirmKey), isNotNull);
    });
  });

  group('the quantity change sheet', () {
    Future<ChangeRentalQuantityChoice? Function()> open(
      WidgetTester tester, {
      int current = 1,
      int held = 1,
      TruckContainers? truck,
    }) => openSheet(
      tester,
      (context) => showChangeRentalQuantitySheet(
        context,
        currentQuantity: current,
        feePerDispenser: 43000,
        held: held,
        truck: truck,
      ),
    );

    Future<void> confirm(WidgetTester tester) async {
      await tester.ensureVisible(
        find.byKey(ChangeRentalQuantitySheet.confirmKey),
      );
      await tester.tap(find.byKey(ChangeRentalQuantitySheet.confirmKey));
      await tester.pumpAndSettle();
    }

    testWidgets('raising with no dispenser on the truck: warns, asks to '
        'confirm; "Cancelar" registers nothing (S18)', (tester) async {
      final result = await open(tester, truck: truckWith(0));

      expectWarnedButEnabled(tester, ChangeRentalQuantitySheet.confirmKey);
      await confirm(tester);
      await answer(tester, 'Cancelar');
      expect(find.text(dialogTitle), findsNothing);
      expect(find.byKey(ChangeRentalQuantitySheet.confirmKey), findsOneWidget);
      expect(result(), isNull);
    });

    testWidgets('raising with no dispenser on the truck: "Confirmar igual" '
        'registers it as a normal confirm (S18)', (tester) async {
      final result = await open(tester, truck: truckWith(0));

      await confirm(tester);
      await answer(tester, 'Confirmar igual');
      expect(find.byKey(ChangeRentalQuantitySheet.confirmKey), findsNothing);
      expect(result(), (quantity: 2, dispensersMoved: 1));
    });

    testWidgets('raising with one on the truck delivering one: allowed', (
      tester,
    ) async {
      final result = await open(tester, truck: truckWith(1));

      expect(find.text(message), findsNothing);
      await confirm(tester);
      expect(find.text(dialogTitle), findsNothing);
      expect(result(), (quantity: 2, dispensersMoved: 1));
    });

    testWidgets('raising delivering none (already held) with an empty '
        'truck: allowed', (tester) async {
      final result = await open(tester, truck: truckWith(0));

      await tester.tap(find.byKey(ChangeRentalQuantitySheet.movedFewerKey));
      await tester.pumpAndSettle();
      expect(find.text(message), findsNothing);
      await confirm(tester);
      expect(result(), (quantity: 2, dispensersMoved: 0));
    });

    testWidgets('without a count (no route today) raising delivering one '
        'warns and asks to confirm (L8, S18)', (tester) async {
      final result = await open(tester);

      expectWarnedButEnabled(tester, ChangeRentalQuantitySheet.confirmKey);
      await confirm(tester);
      await answer(tester, 'Cancelar');
      expect(result(), isNull);
      await confirm(tester);
      await answer(tester, 'Confirmar igual');
      expect(result(), (quantity: 2, dispensersMoved: 1));
    });

    testWidgets('without a count raising delivering none is allowed', (
      tester,
    ) async {
      final result = await open(tester);

      await tester.tap(find.byKey(ChangeRentalQuantitySheet.movedFewerKey));
      await tester.pumpAndSettle();
      expect(find.text(message), findsNothing);
      await confirm(tester);
      expect(result(), (quantity: 2, dispensersMoved: 0));
    });

    testWidgets('without a count going down never blocks', (tester) async {
      final result = await open(tester, current: 2, held: 2);

      await tester.tap(find.byKey(ChangeRentalQuantitySheet.quantityFewerKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ChangeRentalQuantitySheet.quantityFewerKey));
      await tester.pumpAndSettle();
      expect(find.text(message), findsNothing);
      await confirm(tester);
      expect(result(), (quantity: 1, dispensersMoved: 1));
    });

    testWidgets('going down never needs the truck', (tester) async {
      final result = await open(
        tester,
        current: 2,
        held: 2,
        truck: truckWith(0),
      );

      await tester.tap(find.byKey(ChangeRentalQuantitySheet.quantityFewerKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ChangeRentalQuantitySheet.quantityFewerKey));
      await tester.pumpAndSettle();
      expect(find.text(message), findsNothing);
      await confirm(tester);
      expect(result(), (quantity: 1, dispensersMoved: 1));
    });
  });
}
