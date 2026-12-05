import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/visits/presentation/widgets/visit_customer_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('tapping the phone opens WhatsApp (S3)', (tester) async {
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: VisitCustomerCard(
            customerName: 'Gustavo Tapia',
            formattedAddress: 'Santiago del Estero 405',
            phone: '387 587-4823',
            onWhatsAppTap: () => opened++,
          ),
        ),
      ),
    );

    await tester.tap(find.text('387 587-4823'));

    expect(opened, 1);
    expect(find.bySemanticsLabel(RegExp('WhatsApp')), findsOneWidget);
  });
}
