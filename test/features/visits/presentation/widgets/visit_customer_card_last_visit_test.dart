import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/presentation/widgets/last_visit_line.dart';
import 'package:app/features/history/domain/last_visit.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/visits/presentation/widgets/visit_customer_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime(2026, 12, 5, 11);

Future<void> _pumpCard(WidgetTester tester, {Widget? lastVisit}) =>
    tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: VisitCustomerCard(
            customerName: 'Gustavo Tapia',
            formattedAddress: 'Santiago del Estero 405',
            phone: '3815550000',
            lastVisit: lastVisit,
          ),
        ),
      ),
    );

Future<void> _pumpLine(WidgetTester tester, LastVisit lastVisit) =>
    tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: LastVisitLine(lastVisit: lastVisit, now: _now),
        ),
      ),
    );

void main() {
  testWidgets('the card shows the last visit under the customer', (
    tester,
  ) async {
    await _pumpCard(
      tester,
      lastVisit: LastVisitLine(
        lastVisit: LastVisit(
          date: DateTime(2026, 12, 2, 10),
          items: const [
            CustomerRecordItem(productName: 'Bidón 20L', quantity: 2),
            CustomerRecordItem(productName: 'Soda', quantity: 1),
          ],
        ),
        now: _now,
      ),
    );

    expect(find.text('Última visita'), findsOneWidget);
    expect(find.text('2/12 · 2 Bidón 20L, 1 Soda'), findsOneWidget);
    // The phone row stays as it was.
    expect(find.text('3815550000'), findsOneWidget);
  });

  testWidgets('without a last visit the card shows no line', (tester) async {
    await _pumpCard(tester);

    expect(find.text('Última visita'), findsNothing);
    expect(find.byType(LastVisitLine), findsNothing);
  });

  testWidgets('a visit without a purchase says so with its outcome', (
    tester,
  ) async {
    await _pumpLine(
      tester,
      LastVisit(date: DateTime(2026, 12, 4, 9), outcomeName: 'Ausente'),
    );
    expect(find.text('Ayer · No compró (Ausente)'), findsOneWidget);

    await _pumpLine(
      tester,
      LastVisit(date: DateTime(2026, 12, 5, 8), outcomeName: 'Sin pedido'),
    );
    expect(find.text('Hoy · No compró (Sin pedido)'), findsOneWidget);
  });

  testWidgets('a visit without a purchase or an outcome says no compró', (
    tester,
  ) async {
    await _pumpLine(tester, LastVisit(date: DateTime(2026, 11, 28, 9)));

    expect(find.text('28/11 · No compró'), findsOneWidget);
  });
}
