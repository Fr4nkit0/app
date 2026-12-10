import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/domain/previous_visit.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/visits/presentation/widgets/previous_visit_section.dart';
import 'package:app/features/visits/presentation/widgets/visit_record_tile.dart';

final _now = DateTime(2026, 12, 9, 11);
final _dec2 = DateTime(2026, 12, 2, 10);

Future<void> _pump(WidgetTester tester, PreviousVisit? visit) async {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: SingleChildScrollView(
          child: PreviousVisitSection(
            visit: visit,
            now: _now,
            containerLabels: const {'BIDON_20L': 'Bidón 20L'},
          ),
        ),
      ),
    ),
  );
}

final _withRecords = PreviousVisit(
  date: _dec2,
  stopId: 'stop-2',
  outcomeName: 'Entregado',
  outcomeCode: 'delivered',
  sales: [
    CustomerRecord(
      id: 'sale-1',
      type: CustomerRecordType.sale,
      date: _dec2,
      amount: 5700,
      saleMethod: PaymentMethod.credit,
      saleItems: const [
        CustomerRecordItem(productName: 'Bidón 20L', quantity: 3),
      ],
    ),
  ],
  payments: [
    CustomerRecord(
      id: 'pay-1',
      type: CustomerRecordType.payment,
      date: _dec2,
      amount: 2000,
      paymentType: PaymentType.cash,
    ),
  ],
  returns: [
    CustomerRecord(
      id: 'mov-1',
      type: CustomerRecordType.containerMovement,
      date: _dec2,
      containerType: 'BIDON_20L',
      returnedQuantity: 2,
    ),
  ],
  rentalDeliveries: [
    CustomerRecord(
      id: 'del-1',
      type: CustomerRecordType.rentalDelivery,
      date: _dec2,
      saleItems: const [CustomerRecordItem(productName: 'Soda', quantity: 4)],
    ),
  ],
);

void main() {
  testWidgets('shows the day of the previous visit and how it ended, '
      'collapsed so the action stays close', (tester) async {
    await _pump(tester, _withRecords);

    expect(find.text('VISITA ANTERIOR'), findsOneWidget);
    expect(find.text('Miércoles 2/12 · hace 7 días'), findsOneWidget);
    expect(find.text('Con venta · \$5.700'), findsOneWidget);
    // The records wait for a tap.
    expect(find.text('3x Bidón 20L'), findsNothing);
  });

  testWidgets('expanded, lists what was recorded at it, read-only', (
    tester,
  ) async {
    await _pump(tester, _withRecords);
    await tester.tap(find.text('Miércoles 2/12 · hace 7 días'));
    await tester.pumpAndSettle();

    expect(find.text('Venta'), findsOneWidget);
    expect(find.text('3x Bidón 20L'), findsOneWidget);
    expect(find.text('FIADO'), findsOneWidget);
    expect(find.text('\$5.700'), findsOneWidget);
    expect(find.text('Cobro registrado'), findsOneWidget);
    expect(find.text('EFECTIVO'), findsOneWidget);
    expect(find.text('\$2.000'), findsOneWidget);
    expect(find.text('Devolución de envases'), findsOneWidget);
    expect(find.text('2 × Bidón 20L'), findsOneWidget);
    expect(find.text('Entrega de alquiler'), findsOneWidget);
    expect(find.text('4 × Soda'), findsOneWidget);
    expect(find.textContaining('Anular'), findsNothing);
  });

  testWidgets('a visit without a sale shows its outcome', (tester) async {
    await _pump(
      tester,
      PreviousVisit(
        date: DateTime(2026, 12, 8, 9),
        stopId: 'stop-8',
        outcomeName: 'Ausente',
        outcomeCode: 'absent',
      ),
    );

    expect(find.text('Martes 8/12 · ayer'), findsOneWidget);
    expect(find.text('Ausente'), findsOneWidget);
    expect(find.byIcon(Icons.person_off_outlined), findsOneWidget);
  });

  testWidgets('a rescheduled visit reads as reprogramada', (tester) async {
    await _pump(
      tester,
      PreviousVisit(
        date: _dec2,
        stopId: 'stop-2',
        outcomeName: 'Reprogramar',
        outcomeCode: 'reschedule',
        outcomeTriggersReschedule: true,
      ),
    );

    expect(find.text('Reprogramada'), findsOneWidget);
  });

  testWidgets('a cancelled sale is marked and the visit did not sell', (
    tester,
  ) async {
    await _pump(
      tester,
      PreviousVisit(
        date: _dec2,
        stopId: 'stop-2',
        outcomeName: 'Sin pedido',
        outcomeCode: 'refused',
        sales: [
          CustomerRecord(
            id: 'sale-x',
            type: CustomerRecordType.sale,
            date: _dec2,
            amount: 1900,
            isCancelled: true,
            saleMethod: PaymentMethod.cash,
            saleItems: const [
              CustomerRecordItem(productName: 'Soda', quantity: 1),
            ],
          ),
        ],
      ),
    );
    expect(find.text('Sin pedido'), findsOneWidget);

    await tester.tap(find.text('Miércoles 2/12 · hace 7 días'));
    await tester.pumpAndSettle();

    // A paid sale carries no method badge: the method lives on its cobro.
    expect(find.text('EFECTIVO'), findsNothing);
    expect(find.text('Anulada'), findsOneWidget);
  });

  testWidgets('the payment method shows on the cobro, not on the paid sale; '
      'a fiado sale keeps FIADO', (tester) async {
    Finder inTile(String title, String text) => find.descendant(
      of: find.ancestor(
        of: find.text(title),
        matching: find.byType(VisitRecordTile),
      ),
      matching: find.text(text),
    );
    await _pump(
      tester,
      PreviousVisit(
        date: _dec2,
        stopId: 'stop-2',
        outcomeName: 'Entregado',
        outcomeCode: 'delivered',
        sales: [
          CustomerRecord(
            id: 'sale-cash',
            type: CustomerRecordType.sale,
            date: _dec2,
            amount: 6500,
            saleMethod: PaymentMethod.cash,
            saleItems: const [
              CustomerRecordItem(productName: 'Bidón 20L', quantity: 1),
            ],
          ),
        ],
        payments: [
          CustomerRecord(
            id: 'pay-cash',
            type: CustomerRecordType.payment,
            date: _dec2,
            amount: 6500,
            saleId: 'sale-cash',
            paymentType: PaymentType.cash,
          ),
        ],
      ),
    );
    await tester.tap(find.text('Miércoles 2/12 · hace 7 días'));
    await tester.pumpAndSettle();

    expect(inTile('Venta', 'EFECTIVO'), findsNothing);
    expect(inTile('Cobro de la venta', 'EFECTIVO'), findsOneWidget);
    expect(find.text('EFECTIVO'), findsOneWidget);
    // The badge replaces the plain "Efectivo" line under the cobro.
    expect(find.text('Efectivo'), findsNothing);
  });

  testWidgets('without a previous visit says so in one muted line', (
    tester,
  ) async {
    await _pump(tester, null);

    expect(find.text('VISITA ANTERIOR'), findsOneWidget);
    expect(find.text('Sin visitas anteriores registradas.'), findsOneWidget);
    expect(find.byType(ExpansionTile), findsNothing);
  });
}
