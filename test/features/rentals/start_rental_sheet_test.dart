import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/presentation/widgets/start_rental_sheet.dart';

/// The containers the customer hands back when the rental starts (S6 a).
void main() {
  const offer = RentalOffer(
    productId: 'rental',
    productName: 'Alquiler',
    containerType: 'FRIO_Y_CALOR',
    includedProductId: 'water',
    includedProductName: 'Bidón 20L',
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

  testWidgets('lists only the types the customer holds, in catalog order, '
      'each from 0 up to the custody', (tester) async {
    final result = await pumpSheet(
      tester,
      custody: const {
        'FRIO_Y_CALOR': 1,
        'BIDON_20L': 2,
        'SIFON': 0,
        ContainerType.skeletonCode: -1,
      },
    );
    await open(tester);

    expect(find.text('Envases que devuelve'), findsOneWidget);
    expect(find.byKey(StartRentalSheet.returnCountKey('SIFON')), findsNothing);
    expect(
      find.byKey(StartRentalSheet.returnCountKey(ContainerType.skeletonCode)),
      findsNothing,
    );
    expect(find.text('Bidón 20L'), findsOneWidget);
    expect(find.text('Dispenser'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Bidón 20L')).dy,
      lessThan(tester.getTopLeft(find.text('Dispenser')).dy),
    );
    expect(count(tester, 'BIDON_20L'), '0');
    expect(count(tester, 'FRIO_Y_CALOR'), '0');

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
    expect(choice.dispenserDelivered, isTrue);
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
}
