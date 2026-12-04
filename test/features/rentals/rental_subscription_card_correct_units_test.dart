import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/rentals/domain/models/units_in_favor.dart';
import 'package:app/features/rentals/presentation/widgets/rental_subscription_card.dart';

/// "Corregir bidones a favor" on the rental card (S4).
void main() {
  const label = 'Corregir bidones a favor';
  const zero = UnitsInFavor(productId: 'soda', productName: 'Sifón', units: 0);
  const water = UnitsInFavor(
    productId: 'water',
    productName: 'Bidón 20L',
    units: 4,
  );

  Future<void> pumpCard(
    WidgetTester tester, {
    required List<UnitsInFavor> units,
    ValueChanged<UnitsInFavor>? onCorrectUnits,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: RentalSubscriptionCard(
          rentals: const [],
          units: units,
          onEnd: (_) {},
          onCorrectUnits: onCorrectUnits,
        ),
      ),
    ),
  );

  testWidgets('offers the correction with units and a callback, and emits '
      'the first product with units', (tester) async {
    UnitsInFavor? asked;
    await pumpCard(
      tester,
      units: const [zero, water],
      onCorrectUnits: (u) => asked = u,
    );

    expect(find.widgetWithText(TextButton, label), findsOneWidget);
    await tester.tap(find.text(label));
    expect(asked, water);
  });

  testWidgets('without a callback there is no correction action', (
    tester,
  ) async {
    await pumpCard(tester, units: const [water]);

    expect(find.text('4 bidones a favor'), findsOneWidget);
    expect(find.text(label), findsNothing);
  });

  testWidgets('without units there is no correction action', (tester) async {
    await pumpCard(tester, units: const [], onCorrectUnits: (_) {});

    expect(find.text(label), findsNothing);
  });
}
