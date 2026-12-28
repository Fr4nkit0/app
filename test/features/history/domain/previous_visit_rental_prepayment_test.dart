import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/domain/previous_visit.dart';

/// field-test-8 S3 (b): a previous visit carries the rental prepayments
/// recorded on it.
void main() {
  final dec19 = DateTime(2026, 12, 19, 10);

  CustomerRecord prepayment(String id, {String? visitId}) => CustomerRecord(
    id: id,
    type: CustomerRecordType.rentalPrepayment,
    date: dec19.add(const Duration(minutes: 5)),
    amount: 86000,
    visitId: visitId,
  );

  final visit = CustomerRecord(
    id: 'v-1',
    type: CustomerRecordType.visit,
    date: dec19,
    stopId: 'stop-1',
  );

  test('a prepayment linked to the visit by its stop goes with it', () {
    final visits = visitsOf([visit, prepayment('pre-1', visitId: 'stop-1')]);

    expect([for (final p in visits.single.rentalPrepayments) p.id], ['pre-1']);
  });

  test("another visit's or an off-route prepayment does not, and a "
      'prepayment alone is not a visit', () {
    final visits = visitsOf([
      visit,
      prepayment('pre-2', visitId: 'stop-2'),
      prepayment('pre-3'),
    ]);

    expect(visits.single.stopId, 'stop-1');
    expect(visits.single.rentalPrepayments, isEmpty);
  });
}
