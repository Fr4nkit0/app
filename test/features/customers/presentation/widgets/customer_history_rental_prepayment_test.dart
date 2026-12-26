import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/presentation/widgets/customer_history_list.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/visits/presentation/widgets/visit_record_tile.dart';

/// field-test-8 S3 (a): the profile Historial lists a rental prepayment.
void main() {
  final now = DateTime(2026, 12, 26, 15);
  final today = DateTime(2026, 12, 26, 10);

  CustomerRecord record({bool cancelled = false}) {
    final prepayment = RentalPrepayment(
      id: 'pre-1',
      rentalId: 'rent-1',
      customerId: 'c-1',
      periods: 2,
      periodFee: 43000,
      amount: 86000,
      method: RentalPrepaymentMethod.cash,
      recordedAt: today,
      status: cancelled
          ? RentalPrepaymentStatus.cancelled
          : RentalPrepaymentStatus.active,
    );
    return CustomerRecord(
      id: 'pre-1',
      type: CustomerRecordType.rentalPrepayment,
      date: today,
      amount: 86000,
      isCancelled: cancelled,
      rentalPrepayment: prepayment,
    );
  }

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
                onCancelSale: (_) {},
                onCancelPayment: (_) {},
                onCancelRentalDelivery: (_) {},
              ),
            ),
          ),
        ),
      );

  testWidgets('a prepayment of 2 cuotas \$86.000 in cash shows its title, '
      'periods, method, rental and amount, with no cancel action', (
    tester,
  ) async {
    await pump(tester, [record()]);

    expect(find.byType(VisitRecordTile), findsOneWidget);
    expect(find.text('Adelanto de alquiler'), findsOneWidget);
    expect(
      find.textContaining('2 cuotas · Efectivo · Alquiler del dispenser'),
      findsOneWidget,
    );
    expect(find.text('\$86.000'), findsOneWidget);
    expect(find.text('Anulado'), findsNothing);
    expect(find.textContaining('Anular'), findsNothing);
  });

  testWidgets('a cancelled prepayment is marked "Anulado"', (tester) async {
    await pump(tester, [record(cancelled: true)]);

    expect(find.text('Adelanto de alquiler'), findsOneWidget);
    expect(find.text('Anulado'), findsOneWidget);
  });
}
