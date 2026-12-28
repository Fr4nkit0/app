import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/presentation/widgets/customer_history_list.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/presentation/widgets/payment_operation_tile.dart';

/// S7: the profile Historial shows one card per collection.
void main() {
  final now = DateTime(2026, 12, 26, 15);
  final today = DateTime(2026, 12, 26, 9);

  late List<String> cancelledPayments;

  setUp(() => cancelledPayments = []);

  Future<void> pump(WidgetTester tester, List<CustomerRecord> records) async {
    tester.view.physicalSize = const Size(400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: CustomerHistoryList(
              records: records,
              containerLabels: const {},
              now: now,
              onCancelSale: (_) {},
              onCancelPayment: cancelledPayments.add,
              onCancelRentalDelivery: (_) {},
            ),
          ),
        ),
      ),
    );
  }

  CustomerRecord payment(
    String id, {
    String? saleId,
    String? operationId,
    int amount = 6500,
    PaymentType type = PaymentType.cash,
    Duration after = Duration.zero,
  }) => CustomerRecord(
    id: id,
    type: CustomerRecordType.payment,
    date: today.add(after),
    amount: amount,
    saleId: saleId,
    paymentType: type,
    operationId: operationId,
  );

  Finder inCard(Finder finder) =>
      find.descendant(of: find.byType(PaymentOperationTile), matching: finder);

  testWidgets('an off-route sale paid with debt in one collection is one '
      'card with both concepts and the total, newest first', (tester) async {
    await pump(tester, [
      payment(
        'pay-debt',
        operationId: 'op-1',
        after: const Duration(milliseconds: 20),
      ),
      CustomerRecord(
        id: 'sale-1',
        type: CustomerRecordType.sale,
        date: today,
        amount: 6500,
      ),
      payment('pay-sale', saleId: 'sale-1', operationId: 'op-1'),
      payment('pay-old', amount: 500, after: const Duration(hours: -1)),
    ]);

    expect(find.byType(PaymentOperationTile), findsOneWidget);
    expect(inCard(find.text('Venta')), findsOneWidget);
    expect(inCard(find.text('Deuda anterior')), findsOneWidget);
    expect(inCard(find.text('\$13.000')), findsOneWidget);
    // The payment of its own keeps its card as before.
    expect(find.text('Cobro'), findsNWidgets(2));
    expect(find.text('\$500'), findsOneWidget);
  });

  testWidgets('"Anular cobro" on the card cancels its debt part only', (
    tester,
  ) async {
    await pump(tester, [
      payment(
        'pay-debt',
        operationId: 'op-1',
        after: const Duration(milliseconds: 20),
      ),
      payment('pay-sale', saleId: 'sale-1', operationId: 'op-1'),
    ]);

    await tester.tap(inCard(find.text('Anular cobro')));

    expect(cancelledPayments, ['pay-debt']);
  });

  testWidgets('a mixed debt payment is one card with "Anular cobro"', (
    tester,
  ) async {
    await pump(tester, [
      payment(
        'pay-transfer',
        operationId: 'op-2',
        amount: 400,
        type: PaymentType.transfer,
        after: const Duration(milliseconds: 10),
      ),
      payment('pay-cash', operationId: 'op-2', amount: 600),
    ]);

    expect(find.byType(PaymentOperationTile), findsOneWidget);
    expect(inCard(find.text('\$1.000')), findsOneWidget);
    expect(inCard(find.text('EFECTIVO')), findsOneWidget);
    expect(inCard(find.text('TRANSFERENCIA')), findsOneWidget);

    await tester.tap(inCard(find.text('Anular cobro')));

    expect(cancelledPayments, ['pay-cash']);
  });
}
