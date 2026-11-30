import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/visits/domain/models/visit_outcome.dart';
import 'package:app/features/visits/domain/models/visit_summary.dart';

const _refused = VisitOutcome(
  id: 2,
  code: 'refused',
  name: 'No quiso',
  triggersReschedule: false,
);

void main() {
  final now = DateTime(2026, 11, 29, 12);
  final arrivedAt = DateTime(2026, 11, 29, 10);

  VisitSummary visit({
    List<PaymentMethod> saleMethods = const [],
    int rentalDeliveries = 0,
  }) => VisitSummary(
    visitId: 'v-1',
    arrivedAt: arrivedAt,
    outcome: _refused,
    saleMethods: saleMethods,
    rentalDeliveries: rentalDeliveries,
  );

  group('isEditableOn', () {
    test('a visit of today without deliveries can be edited', () {
      expect(visit().isEditableOn(now), isTrue);
    });

    test('a visit with a sale cannot be edited', () {
      expect(
        visit(saleMethods: [PaymentMethod.cash]).isEditableOn(now),
        isFalse,
      );
    });

    test('a visit with a rental delivery cannot be edited, as with a '
        'sale', () {
      expect(visit(rentalDeliveries: 1).isEditableOn(now), isFalse);
    });
  });

  group('hasDeliveries', () {
    test('is true with sales or rental deliveries', () {
      expect(visit().hasDeliveries, isFalse);
      expect(visit(saleMethods: [PaymentMethod.cash]).hasDeliveries, isTrue);
      expect(visit(rentalDeliveries: 1).hasDeliveries, isTrue);
    });
  });
}
