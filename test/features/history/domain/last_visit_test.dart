import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/history/domain/last_visit.dart';
import 'package:app/features/history/domain/models/customer_record.dart';

CustomerRecord _visit(
  String id, {
  required String stopId,
  required DateTime date,
  String? outcome,
}) => CustomerRecord(
  id: id,
  type: CustomerRecordType.visit,
  date: date,
  stopId: stopId,
  outcomeName: outcome,
);

CustomerRecord _sale(
  String id, {
  required DateTime date,
  String? visitId,
  List<CustomerRecordItem> items = const [],
  bool isCancelled = false,
}) => CustomerRecord(
  id: id,
  type: CustomerRecordType.sale,
  date: date,
  amount: 1000,
  visitId: visitId,
  saleItems: items,
  isCancelled: isCancelled,
);

CustomerRecordItem _item(String name, int quantity) =>
    CustomerRecordItem(productName: name, quantity: quantity);

void main() {
  final dec2 = DateTime(2026, 12, 2, 10);
  final dec3 = DateTime(2026, 12, 3, 10);
  final dec5 = DateTime(2026, 12, 5, 10);

  group('lastVisitOf', () {
    test('a visit with a sale lists what was bought, summed per product', () {
      final last = lastVisitOf([
        _sale(
          'sale-2',
          date: dec3.add(const Duration(minutes: 9)),
          visitId: 'stop-3',
          items: [_item('Soda', 1)],
        ),
        _sale(
          'sale-1',
          date: dec3.add(const Duration(minutes: 5)),
          visitId: 'stop-3',
          items: [_item('Bidón 20L', 1), _item('Soda', 0)],
        ),
        _visit('visit-3', stopId: 'stop-3', date: dec3, outcome: 'Entregado'),
        _sale(
          'sale-0',
          date: dec3.add(const Duration(minutes: 1)),
          visitId: 'stop-3',
          items: [_item('Bidón 20L', 1)],
        ),
      ])!;

      expect(last.date, dec3);
      expect(last.bought, isTrue);
      expect(
        [for (final i in last.items) '${i.quantity} ${i.productName}'],
        ['2 Bidón 20L', '1 Soda'],
      );
    });

    test('a sale linked to the visit id (not the stop) counts too', () {
      final last = lastVisitOf([
        _sale(
          'sale-1',
          date: dec3,
          visitId: 'visit-3',
          items: [_item('Soda', 2)],
        ),
        _visit('visit-3', stopId: 'stop-3', date: dec3, outcome: 'Entregado'),
      ])!;

      expect(last.date, dec3);
      expect(last.items.single.quantity, 2);
    });

    test('an absent visit did not buy and keeps its outcome', () {
      final last = lastVisitOf([
        _visit('visit-3', stopId: 'stop-3', date: dec3, outcome: 'Ausente'),
        _sale(
          'sale-1',
          date: dec2,
          visitId: 'stop-2',
          items: [_item('Soda', 1)],
        ),
        _visit('visit-2', stopId: 'stop-2', date: dec2, outcome: 'Entregado'),
      ])!;

      expect(last.date, dec3);
      expect(last.bought, isFalse);
      expect(last.items, isEmpty);
      expect(last.outcomeName, 'Ausente');
    });

    test('a visit without an order did not buy', () {
      final last = lastVisitOf([
        _visit('visit-3', stopId: 'stop-3', date: dec3, outcome: 'Sin pedido'),
      ])!;

      expect(last.bought, isFalse);
      expect(last.outcomeName, 'Sin pedido');
    });

    test('a cancelled sale is not a purchase', () {
      final last = lastVisitOf([
        _sale(
          'sale-1',
          date: dec3,
          visitId: 'stop-3',
          items: [_item('Soda', 1)],
          isCancelled: true,
        ),
        _visit('visit-3', stopId: 'stop-3', date: dec3, outcome: 'Entregado'),
      ])!;

      expect(last.bought, isFalse);
      expect(last.outcomeName, 'Entregado');
    });

    test('a rejected rental delivery is not a purchase', () {
      final last = lastVisitOf([
        CustomerRecord(
          id: 'del-1',
          type: CustomerRecordType.rentalDelivery,
          date: dec3,
          visitId: 'stop-3',
          isRejected: true,
          saleItems: [_item('Bidón 20L', 2)],
        ),
        _visit('visit-3', stopId: 'stop-3', date: dec3, outcome: 'Entregado'),
      ])!;

      expect(last.bought, isFalse);
    });

    test('a cancelled sale alone is not a visit', () {
      final last = lastVisitOf([
        _sale(
          'sale-9',
          date: dec5,
          items: [_item('Soda', 1)],
          isCancelled: true,
        ),
        _visit('visit-2', stopId: 'stop-2', date: dec2, outcome: 'Ausente'),
      ])!;

      expect(last.date, dec2);
      expect(last.outcomeName, 'Ausente');
    });

    test('an off-route sale counts as a visit of its own', () {
      final last = lastVisitOf([
        _sale('sale-9', date: dec5, items: [_item('Soda', 3)]),
        _visit('visit-2', stopId: 'stop-2', date: dec2, outcome: 'Ausente'),
      ])!;

      expect(last.date, dec5);
      expect(last.items.single.productName, 'Soda');
      expect(last.outcomeName, isNull);
    });

    test('the current stop is left out, with its sales', () {
      final last = lastVisitOf([
        _sale(
          'sale-today',
          date: dec5,
          visitId: 'stop-5',
          items: [_item('Soda', 6)],
        ),
        _visit('visit-5', stopId: 'stop-5', date: dec5, outcome: 'Entregado'),
        _visit('visit-2', stopId: 'stop-2', date: dec2, outcome: 'Ausente'),
      ], currentStopId: 'stop-5')!;

      expect(last.date, dec2);
      expect(last.outcomeName, 'Ausente');
    });

    test('payments and container movements alone are not a visit', () {
      final last = lastVisitOf([
        CustomerRecord(
          id: 'pay-1',
          type: CustomerRecordType.payment,
          date: dec5,
          amount: 500,
        ),
        CustomerRecord(
          id: 'mov-1',
          type: CustomerRecordType.containerMovement,
          date: dec5,
          returnedQuantity: 2,
        ),
      ]);

      expect(last, isNull);
    });

    test('no previous visit gives nothing', () {
      expect(lastVisitOf(const []), isNull);
      expect(
        lastVisitOf([
          _visit('visit-5', stopId: 'stop-5', date: dec5, outcome: 'Ausente'),
        ], currentStopId: 'stop-5'),
        isNull,
      );
    });

    test(
      'before a day, like VISITA ANTERIOR, today\'s visits are left out',
      () {
        final last = lastVisitOf([
          _visit(
            'visit-10',
            stopId: 'stop-10',
            date: DateTime(2026, 12, 10, 9),
          ),
          _visit('visit-5', stopId: 'stop-5', date: dec5, outcome: 'Ausente'),
        ], beforeDay: DateTime(2026, 12, 10, 18));

        expect(last!.date, dec5);
        expect(last.outcomeName, 'Ausente');
      },
    );
  });
}
