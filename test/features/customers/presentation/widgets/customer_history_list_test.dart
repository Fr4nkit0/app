import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/presentation/widgets/customer_history_list.dart';
import 'package:app/features/history/domain/models/customer_record.dart';

void main() {
  final now = DateTime(2026, 10, 31, 15);
  final today = DateTime(2026, 10, 31, 9);

  late List<String> cancelledSales;
  late List<String> cancelledPayments;
  late List<String> cancelledDeliveries;

  setUp(() {
    cancelledSales = [];
    cancelledPayments = [];
    cancelledDeliveries = [];
  });

  Future<void> pump(WidgetTester tester, List<CustomerRecord> records) =>
      tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: CustomerHistoryList(
                records: records,
                containerLabels: const {},
                now: now,
                onCancelSale: cancelledSales.add,
                onCancelPayment: cancelledPayments.add,
                onCancelRentalDelivery: cancelledDeliveries.add,
              ),
            ),
          ),
        ),
      );

  testWidgets('an off-route sale and debt payment of today offer to be '
      'cancelled', (tester) async {
    await pump(tester, [
      CustomerRecord(
        id: 'sale-1',
        type: CustomerRecordType.sale,
        date: today,
        amount: 300,
      ),
      CustomerRecord(
        id: 'pay-1',
        type: CustomerRecordType.payment,
        date: today,
        amount: 250,
      ),
    ]);

    await tester.tap(find.text('Anular venta'));
    await tester.tap(find.text('Anular cobro'));

    expect(cancelledSales, ['sale-1']);
    expect(cancelledPayments, ['pay-1']);
  });

  testWidgets('cancelled, old, visit and sale-settling records offer '
      'nothing', (tester) async {
    await pump(tester, [
      CustomerRecord(
        id: 'cancelled',
        type: CustomerRecordType.sale,
        date: today,
        isCancelled: true,
      ),
      CustomerRecord(
        id: 'old',
        type: CustomerRecordType.sale,
        date: DateTime(2026, 10, 30, 9),
      ),
      CustomerRecord(
        id: 'visit-sale',
        type: CustomerRecordType.sale,
        date: today,
        visitId: 'stop-1',
      ),
      CustomerRecord(
        id: 'settling',
        type: CustomerRecordType.payment,
        date: today,
        saleId: 'old',
      ),
      CustomerRecord(
        id: 'old-payment',
        type: CustomerRecordType.payment,
        date: DateTime(2026, 10, 30, 9),
      ),
    ]);

    expect(find.text('Anular venta'), findsNothing);
    expect(find.text('Anular cobro'), findsNothing);
  });

  testWidgets('a rental delivery lists its units with no amount or method '
      'and offers to be cancelled (S1)', (tester) async {
    await pump(tester, [
      CustomerRecord(
        id: 'del-1',
        type: CustomerRecordType.rentalDelivery,
        date: today,
        saleItems: const [
          CustomerRecordItem(productName: 'Bidón 20L', quantity: 3),
        ],
      ),
    ]);

    expect(find.text('Entrega de alquiler'), findsOneWidget);
    expect(find.textContaining('3 × Bidón 20L'), findsOneWidget);
    expect(find.textContaining('Efectivo'), findsNothing);
    expect(find.textContaining('\$'), findsNothing);
    expect(find.text('Anular venta'), findsNothing);

    await tester.tap(find.text('Anular entrega'));

    expect(cancelledDeliveries, ['del-1']);
    expect(cancelledSales, isEmpty);
  });

  testWidgets('a cancelled, old or visit rental delivery offers nothing and '
      'a cancelled one says so', (tester) async {
    await pump(tester, [
      CustomerRecord(
        id: 'cancelled',
        type: CustomerRecordType.rentalDelivery,
        date: today,
        isCancelled: true,
      ),
      CustomerRecord(
        id: 'old',
        type: CustomerRecordType.rentalDelivery,
        date: DateTime(2026, 10, 30, 9),
      ),
      CustomerRecord(
        id: 'visit',
        type: CustomerRecordType.rentalDelivery,
        date: today,
        visitId: 'stop-1',
      ),
    ]);

    expect(find.text('Anular entrega'), findsNothing);
    expect(find.text('Anulada'), findsOneWidget);
  });

  testWidgets('a record the office cancelled says so', (tester) async {
    await pump(tester, [
      CustomerRecord(
        id: 'sale-1',
        type: CustomerRecordType.sale,
        date: today,
        isCancelled: true,
        cancelledByAdmin: true,
      ),
      CustomerRecord(
        id: 'pay-1',
        type: CustomerRecordType.payment,
        date: today,
        isCancelled: true,
        cancelledByAdmin: true,
      ),
      CustomerRecord(
        id: 'pay-2',
        type: CustomerRecordType.payment,
        date: today,
        isCancelled: true,
      ),
    ]);

    expect(find.text('Anulada por el administrador'), findsOneWidget);
    expect(find.text('Anulado por el administrador'), findsOneWidget);
    expect(find.text('Anulado'), findsOneWidget);
  });
}
