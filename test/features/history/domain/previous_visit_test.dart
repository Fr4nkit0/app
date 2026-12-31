import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/domain/models/reschedule_target.dart';
import 'package:app/features/history/domain/previous_visit.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';

CustomerRecord _visit(
  String id, {
  required String stopId,
  required DateTime date,
  String? outcome,
  String? code,
  bool reschedules = false,
}) => CustomerRecord(
  id: id,
  type: CustomerRecordType.visit,
  date: date,
  stopId: stopId,
  outcomeName: outcome,
  outcomeCode: code,
  outcomeTriggersReschedule: reschedules,
);

CustomerRecord _sale(
  String id, {
  required DateTime date,
  String? visitId,
  bool isCancelled = false,
}) => CustomerRecord(
  id: id,
  type: CustomerRecordType.sale,
  date: date,
  amount: 5700,
  visitId: visitId,
  saleMethod: PaymentMethod.cash,
  saleItems: const [CustomerRecordItem(productName: 'Bidón 20L', quantity: 3)],
  isCancelled: isCancelled,
);

CustomerRecord _payment(
  String id, {
  required DateTime date,
  String? visitId,
  String? saleId,
}) => CustomerRecord(
  id: id,
  type: CustomerRecordType.payment,
  date: date,
  amount: 2000,
  visitId: visitId,
  saleId: saleId,
  paymentType: PaymentType.cash,
);

CustomerRecord _movement(
  String id, {
  required DateTime date,
  String? visitId,
  String? saleId,
  int returned = 2,
  bool isCancelled = false,
}) => CustomerRecord(
  id: id,
  type: CustomerRecordType.containerMovement,
  date: date,
  visitId: visitId,
  saleId: saleId,
  containerType: 'BIDON_20L',
  returnedQuantity: returned,
  isCancelled: isCancelled,
);

void main() {
  final dec2 = DateTime(2026, 12, 2, 10);
  final dec5 = DateTime(2026, 12, 5, 10);
  final dec9 = DateTime(2026, 12, 9, 10);

  group('previousVisitOf', () {
    test('leaves out the current stop and picks the newest earlier visit', () {
      final previous = previousVisitOf([
        _visit('visit-9', stopId: 'stop-9', date: dec9, outcome: 'Entregado'),
        _sale('sale-9', date: dec9, visitId: 'stop-9'),
        _visit('visit-5', stopId: 'stop-5', date: dec5, outcome: 'Ausente'),
        _visit('visit-2', stopId: 'stop-2', date: dec2, outcome: 'Entregado'),
        _sale('sale-2', date: dec2, visitId: 'stop-2'),
      ], currentStopId: 'stop-9')!;

      expect(previous.date, dec5);
      expect(previous.stopId, 'stop-5');
      expect(previous.outcomeName, 'Ausente');
      expect(previous.sales, isEmpty);
    });

    test('groups the sales, payments, returns and rental deliveries of the '
        'visit, by its stop or by the visit itself', () {
      DateTime at(int minutes) => dec5.add(Duration(minutes: minutes));
      final previous = previousVisitOf([
        _visit(
          'visit-5',
          stopId: 'stop-5',
          date: dec5,
          outcome: 'Entregado',
          code: 'delivered',
        ),
        _sale('sale-a', date: at(6), visitId: 'stop-5'),
        // Bootstrapped records link the server visit, not the stop.
        _sale('sale-b', date: at(7), visitId: 'visit-5'),
        _payment('pay-a', date: at(8), visitId: 'stop-5'),
        // A sale's payment and movement may carry only the sale.
        _payment('pay-b', date: at(9), saleId: 'sale-b'),
        _movement('mov-a', date: at(10), visitId: 'stop-5'),
        _movement('mov-b', date: at(11), saleId: 'sale-a'),
        // A delivery only, nothing returned: not a return.
        _movement('mov-c', date: at(12), visitId: 'stop-5', returned: 0),
        CustomerRecord(
          id: 'del-a',
          type: CustomerRecordType.rentalDelivery,
          date: at(13),
          visitId: 'stop-5',
          saleItems: const [
            CustomerRecordItem(productName: 'Bidón 20L', quantity: 2),
          ],
        ),
        // Another visit's and off-route records stay out.
        _visit('visit-2', stopId: 'stop-2', date: dec2),
        _sale('sale-2', date: dec2, visitId: 'stop-2'),
        _payment('pay-off', date: at(14)),
        _movement('mov-off', date: at(15)),
      ], currentStopId: 'stop-9')!;

      expect(previous.outcomeCode, 'delivered');
      expect(previous.sales.map((r) => r.id), ['sale-a', 'sale-b']);
      expect(previous.payments.map((r) => r.id), ['pay-a', 'pay-b']);
      expect(previous.returns.map((r) => r.id), ['mov-a', 'mov-b']);
      expect(previous.rentalDeliveries.map((r) => r.id), ['del-a']);
      expect(previous.hasSales, isTrue);
    });

    test('a cancelled sale is listed but the visit did not sell', () {
      final previous = previousVisitOf([
        _visit('visit-5', stopId: 'stop-5', date: dec5, outcome: 'Sin pedido'),
        _sale('sale-x', date: dec5, visitId: 'stop-5', isCancelled: true),
      ])!;

      expect(previous.sales.single.isCancelled, isTrue);
      expect(previous.hasSales, isFalse);
    });

    test('a rescheduled visit keeps its outcome code and reschedule flag', () {
      final previous = previousVisitOf([
        _visit(
          'visit-5',
          stopId: 'stop-5',
          date: dec5,
          outcome: 'Reprogramar',
          code: 'reschedule',
          reschedules: true,
        ),
      ])!;

      expect(previous.outcomeCode, 'reschedule');
      expect(previous.outcomeTriggersReschedule, isTrue);
    });

    test('a rescheduled visit keeps where it was moved to (S2)', () {
      final target = RescheduleTarget(
        DateTime(2026, 12, 10, 10),
        hasTime: true,
      );
      final previous = previousVisitOf([
        CustomerRecord(
          id: 'visit-5',
          type: CustomerRecordType.visit,
          date: dec5,
          stopId: 'stop-5',
          outcomeName: 'Reprogramar',
          outcomeCode: 'reschedule',
          outcomeTriggersReschedule: true,
          rescheduledTo: target,
        ),
      ])!;

      expect(previous.rescheduledTo, target);
    });

    test('an off-route sale is a visit of its own, with its payment', () {
      final previous = previousVisitOf([
        _sale('sale-off', date: dec5),
        _payment('pay-off', date: dec5, saleId: 'sale-off'),
        _visit('visit-2', stopId: 'stop-2', date: dec2, outcome: 'Ausente'),
      ])!;

      expect(previous.date, dec5);
      expect(previous.outcomeName, isNull);
      expect(previous.sales.single.id, 'sale-off');
      expect(previous.payments.single.id, 'pay-off');
    });

    test('payments and returns alone are not a visit', () {
      expect(
        previousVisitOf([
          _payment('pay-1', date: dec5, visitId: 'stop-5'),
          _movement('mov-1', date: dec5, visitId: 'stop-5'),
        ]),
        isNull,
      );
    });

    test('no previous visit gives nothing', () {
      expect(previousVisitOf(const []), isNull);
      expect(
        previousVisitOf([
          _visit('visit-9', stopId: 'stop-9', date: dec9, outcome: 'Ausente'),
          _sale('sale-9', date: dec9, visitId: 'stop-9'),
        ], currentStopId: 'stop-9'),
        isNull,
      );
    });
  });
  group('visitsOf', () {
    test('lists every visit newest first, leaving out the excluded stop', () {
      final visits = visitsOf([
        _visit('visit-2', stopId: 'stop-2', date: dec2, outcome: 'Entregado'),
        _sale('sale-2', date: dec2, visitId: 'stop-2'),
        _visit('visit-9', stopId: 'stop-9', date: dec9, outcome: 'Entregado'),
        _sale('sale-off', date: dec5.add(const Duration(hours: 2))),
        _visit('visit-5', stopId: 'stop-5', date: dec5, outcome: 'Ausente'),
        // Payments alone are not a visit.
        _payment('pay-x', date: dec9, visitId: 'stop-x'),
      ], excludeStopId: 'stop-9');

      expect(
        [for (final v in visits) v.stopId ?? v.sales.single.id],
        ['sale-off', 'stop-5', 'stop-2'],
      );
      expect(visits.last.sales.single.id, 'sale-2');
    });

    test('without an excluded stop every visit is listed', () {
      final visits = visitsOf([
        _visit('visit-9', stopId: 'stop-9', date: dec9),
        _visit('visit-5', stopId: 'stop-5', date: dec5),
      ]);

      expect([for (final v in visits) v.stopId], ['stop-9', 'stop-5']);
      expect(visitsOf(const []), isEmpty);
    });
  });

  group('previousVisitOf before a day', () {
    // Ana Escudero (L9): today, 10/12, her stop was rescheduled within the
    // day; the original stop is a visit of today, the new one is pending.
    final dec7 = DateTime(2026, 12, 7, 11);
    final dec10 = DateTime(2026, 12, 10, 9, 30);
    final records = [
      _visit(
        'visit-10',
        stopId: 'stop-original',
        date: dec10,
        outcome: 'Reprogramar',
        code: 'reschedule',
        reschedules: true,
      ),
      _visit('visit-7', stopId: 'stop-7', date: dec7, outcome: 'Entregado'),
      _sale('sale-7', date: dec7, visitId: 'stop-7'),
    ];

    test("today's visits do not hide the previous day's visit", () {
      final previous = previousVisitOf(
        records,
        currentStopId: 'stop-new',
        beforeDay: DateTime(2026, 12, 10, 18),
      )!;

      expect(previous.stopId, 'stop-7');
      expect(previous.date, dec7);
    });

    test('without a day the newest other visit is still picked', () {
      expect(
        previousVisitOf(records, currentStopId: 'stop-new')!.stopId,
        'stop-original',
      );
    });

    test('a visit earlier the same local day is left out, the day before '
        'is kept', () {
      final previous = previousVisitOf([
        _visit('visit-a', stopId: 'stop-a', date: DateTime(2026, 12, 10)),
        _visit(
          'visit-b',
          stopId: 'stop-b',
          date: DateTime(2026, 12, 9, 23, 59),
        ),
      ], beforeDay: DateTime(2026, 12, 10, 8));

      expect(previous!.stopId, 'stop-b');
      expect(
        previousVisitOf([
          _visit('visit-a', stopId: 'stop-a', date: DateTime(2026, 12, 10)),
        ], beforeDay: DateTime(2026, 12, 10, 8)),
        isNull,
      );
    });
  });
}
