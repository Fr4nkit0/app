import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/app.theme.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/sales/domain/models/sale_draft_state.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/presentation/widgets/sale_bottle_debt_callout.dart';

const _water = Product(
  id: 'water',
  name: 'Bidón 20L',
  unitLabel: '',
  price: 6500,
);

/// S6 (field-test-8): the warning callout when the customer is left owing
/// bidones after the sale.
void main() {
  Future<void> pump(WidgetTester tester, int units) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(body: SaleBottleDebtCallout(units: units)),
    ),
  );

  testWidgets('owing 3 shows the plural copy with a warning icon in warning '
      'tokens', (tester) async {
    await pump(tester, 3);

    const copy =
        'El cliente quedará debiendo 3 bidones de agua. Se descontarán en el '
        'ciclo del mes siguiente.';
    expect(find.text(copy), findsOneWidget);
    final icon = tester.widget<Icon>(find.byIcon(Icons.warning_amber_rounded));
    expect(icon.color, MarilinColors.warning);
    expect(find.byIcon(Icons.info_outline), findsNothing);
  });

  testWidgets('owing 1 shows the singular copy', (tester) async {
    await pump(tester, 1);

    expect(
      find.text(
        'El cliente quedará debiendo 1 bidón de agua. Se descontarán en el '
        'ciclo del mes siguiente.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('nothing when not owing', (tester) async {
    await pump(tester, 0);

    expect(find.textContaining('quedará debiendo'), findsNothing);
    expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
  });

  group('unitsOwedTotal', () {
    test('adds the units every product is left below zero', () {
      const draft = SaleDraftState(
        items: [SaleItem(product: _water, quantity: 5)],
        unitsInFavor: {'water': 2},
        rentalProducts: {'water'},
      );
      expect(unitsOwedTotal(draft), 3);
    });

    test('zero while the units in favor cover the delivery', () {
      const draft = SaleDraftState(
        items: [SaleItem(product: _water, quantity: 2)],
        unitsInFavor: {'water': 2},
        rentalProducts: {'water'},
      );
      expect(unitsOwedTotal(draft), 0);
    });
  });
}
