import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/domain/previous_visit.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/visits/presentation/widgets/previous_visit_section.dart';

/// field-test-8 S3 (b): VISITA ANTERIOR lists its rental prepayments.
void main() {
  final now = DateTime(2026, 12, 26, 11);
  final dec19 = DateTime(2026, 12, 19, 10);

  testWidgets('a prepayment of the visit shows its title, periods, method, '
      'rental and amount', (tester) async {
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
                rentalPrepayments: [
                  CustomerRecord(
                    id: 'pre-1',
                    type: CustomerRecordType.rentalPrepayment,
                    date: dec19,
                    amount: 43000,
                    visitId: 'stop-2',
                    isCancelled: true,
                    rentalPrepayment: RentalPrepayment(
                      id: 'pre-1',
                      rentalId: 'rent-1',
                      customerId: 'c-1',
                      periods: 1,
                      periodFee: 43000,
                      amount: 43000,
                      method: RentalPrepaymentMethod.transfer,
                      recordedAt: dec19,
                      status: RentalPrepaymentStatus.cancelled,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Adelanto de alquiler'), findsOneWidget);
    expect(
      find.text('1 cuota · Transferencia · Alquiler del dispenser'),
      findsOneWidget,
    );
    expect(find.text('\$43.000'), findsOneWidget);
    expect(find.text('Anulado'), findsOneWidget);
  });
}
