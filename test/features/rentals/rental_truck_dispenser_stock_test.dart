import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/inventory/domain/models/truck_containers.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/presentation/widgets/change_rental_quantity_sheet.dart';
import 'package:app/features/rentals/presentation/widgets/start_rental_sheet.dart';

/// Rentals available for a rental product are the dispensers on today's
/// truck for its container type (field test 5, S12): starting or raising a
/// rental that delivers N dispensers needs N on the truck, else the confirm
/// is blocked with "Sin dispensers cargados en el camión". Without a count
/// (no route today, or it cannot be read) nothing was loaded, so it blocks
/// too (L8). Delivering none needs nothing.
void main() {
  const message = 'Sin dispensers cargados en el camión';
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

    testWidgets('no dispenser on the truck while one is delivered: blocked '
        'with the message', (tester) async {
      final result = await open(tester, truck: {'FRIO_Y_CALOR': truckWith(0)});

      expect(find.text(message), findsOneWidget);
      expect(onPressedOf(tester, StartRentalSheet.confirmKey), isNull);
      await confirm(tester);
      expect(result(), isNull);
    });

    testWidgets('a truck that went below zero blocks too', (tester) async {
      await open(tester, truck: {'FRIO_Y_CALOR': truckWith(-1)});

      expect(find.text(message), findsOneWidget);
      expect(onPressedOf(tester, StartRentalSheet.confirmKey), isNull);
    });

    testWidgets('one dispenser on the truck for the one delivered: '
        'allowed', (tester) async {
      final result = await open(tester, truck: {'FRIO_Y_CALOR': truckWith(1)});

      expect(find.text(message), findsNothing);
      await confirm(tester);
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

    testWidgets('without a count (no route today) delivering one is '
        'blocked (L8)', (tester) async {
      final result = await open(tester);

      expect(find.text(message), findsOneWidget);
      expect(onPressedOf(tester, StartRentalSheet.confirmKey), isNull);
      await confirm(tester);
      expect(result(), isNull);
    });

    testWidgets('without a count delivering none is allowed', (tester) async {
      final result = await open(tester, custody: const {'FRIO_Y_CALOR': 1});

      expect(find.text(message), findsNothing);
      await confirm(tester);
      expect(result()!.dispensersDelivered, 0);
    });

    testWidgets('a count of another container type does not count', (
      tester,
    ) async {
      await open(tester, truck: {'BIDON_20L': truckWith(5)});

      expect(find.text(message), findsOneWidget);
      expect(onPressedOf(tester, StartRentalSheet.confirmKey), isNull);
    });

    testWidgets('more dispensers than the truck carries block; fewer '
        'unblock', (tester) async {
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
      expect(find.text(message), findsOneWidget);
      expect(onPressedOf(tester, StartRentalSheet.confirmKey), isNull);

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

    testWidgets('raising with no dispenser on the truck: blocked with the '
        'message', (tester) async {
      final result = await open(tester, truck: truckWith(0));

      expect(find.text(message), findsOneWidget);
      expect(onPressedOf(tester, ChangeRentalQuantitySheet.confirmKey), isNull);
      await confirm(tester);
      expect(result(), isNull);
    });

    testWidgets('raising with one on the truck delivering one: allowed', (
      tester,
    ) async {
      final result = await open(tester, truck: truckWith(1));

      expect(find.text(message), findsNothing);
      await confirm(tester);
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
        'is blocked (L8)', (tester) async {
      final result = await open(tester);

      expect(find.text(message), findsOneWidget);
      expect(onPressedOf(tester, ChangeRentalQuantitySheet.confirmKey), isNull);
      await confirm(tester);
      expect(result(), isNull);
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
