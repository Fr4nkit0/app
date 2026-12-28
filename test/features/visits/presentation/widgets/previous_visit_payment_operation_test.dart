import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/domain/previous_visit.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/presentation/widgets/payment_operation_tile.dart';
import 'package:app/features/visits/presentation/widgets/previous_visit_section.dart';

/// S7: VISITA ANTERIOR shows one card per collection, read-only.
void main() {
  final now = DateTime(2026, 12, 26, 11);
  final dec19 = DateTime(2026, 12, 19, 10);

  CustomerRecord payment(
    String id, {
    String? saleId,
    String? operationId,
    int amount = 6500,
    Duration after = Duration.zero,
  }) => CustomerRecord(
    id: id,
    type: CustomerRecordType.payment,
    date: dec19.add(after),
    amount: amount,
    saleId: saleId,
    visitId: 'stop-2',
    paymentType: PaymentType.cash,
    operationId: operationId,
  );

  testWidgets('a collection of a sale and debt is one card with its concepts '
      'and total, and no cancellation', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: PreviousVisitSection(
              initiallyExpanded: true,
              now: now,
              visit: PreviousVisit(
                date: dec19,
                stopId: 'stop-2',
                outcomeName: 'Entregado',
                outcomeCode: 'delivered',
                sales: [
                  CustomerRecord(
                    id: 'sale-1',
                    type: CustomerRecordType.sale,
                    date: dec19,
                    amount: 6500,
                    visitId: 'stop-2',
                  ),
                ],
                payments: [
                  payment('pay-sale', saleId: 'sale-1', operationId: 'op-1'),
                  payment(
                    'pay-debt',
                    operationId: 'op-1',
                    after: const Duration(milliseconds: 20),
                  ),
                  payment(
                    'pay-old',
                    amount: 500,
                    after: const Duration(minutes: 5),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final card = find.byType(PaymentOperationTile);
    expect(card, findsOneWidget);
    Finder inCard(Finder f) => find.descendant(of: card, matching: f);
    expect(inCard(find.text('Venta')), findsOneWidget);
    expect(inCard(find.text('Deuda anterior')), findsOneWidget);
    expect(inCard(find.text('\$13.000')), findsOneWidget);
    expect(find.text('Anular cobro'), findsNothing);
    // The payment of its own keeps its row as before.
    expect(find.text('Cobro registrado'), findsOneWidget);
    expect(find.text('Cobro de la venta'), findsNothing);
  });
}
