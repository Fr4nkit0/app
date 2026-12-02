import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/visits/presentation/widgets/visit_customer_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, {VoidCallback? onOpenProfile}) =>
    tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: VisitCustomerCard(
            customerName: 'Gustavo Tapia',
            customerNumber: 98,
            formattedAddress: 'Santiago del Estero 405',
            onOpenProfile: onOpenProfile,
          ),
        ),
      ),
    );

void main() {
  testWidgets('tapping the name or the number opens the customer profile', (
    tester,
  ) async {
    var opened = 0;
    await _pump(tester, onOpenProfile: () => opened++);

    await tester.tap(find.text('Gustavo Tapia'));
    await tester.tap(find.text('#98'));

    expect(opened, 2);
    expect(find.bySemanticsLabel(RegExp('Ver perfil')), findsOneWidget);
  });

  testWidgets('without a profile callback the name is plain text', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.byType(InkWell), findsNothing);
    expect(find.text('Gustavo Tapia'), findsOneWidget);
  });
}
