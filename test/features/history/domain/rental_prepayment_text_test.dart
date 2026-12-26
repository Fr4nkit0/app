import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/history/domain/rental_prepayment_text.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';

RentalPrepayment _prepayment(
  RentalPrepaymentMethod method, {
  int? cash,
  int? transfer,
}) => RentalPrepayment(
  id: 'pp-1',
  rentalId: 'r-1',
  customerId: 'c-1',
  periods: 2,
  periodFee: 43000,
  amount: 86000,
  method: method,
  recordedAt: DateTime(2026, 12, 26, 10),
  status: RentalPrepaymentStatus.active,
  cashAmount: cash,
  transferAmount: transfer,
);

void main() {
  test('a single method prepayment shows its method (field test 8, S3)', () {
    expect(
      rentalPrepaymentDetail(_prepayment(RentalPrepaymentMethod.cash)),
      '2 cuotas · Efectivo · Alquiler del dispenser',
    );
    expect(
      rentalPrepaymentMethodText(_prepayment(RentalPrepaymentMethod.transfer)),
      'Transferencia',
    );
  });

  test('a mixed prepayment shows its cash and transfer parts (S3, S4)', () {
    final mixed = _prepayment(
      RentalPrepaymentMethod.mixed,
      cash: 50000,
      transfer: 36000,
    );

    expect(
      rentalPrepaymentMethodText(mixed),
      'Mixto (Efectivo \$50.000 + Transferencia \$36.000)',
    );
    expect(
      rentalPrepaymentDetail(mixed),
      '2 cuotas · Mixto (Efectivo \$50.000 + Transferencia \$36.000) · '
      'Alquiler del dispenser',
    );
  });
}
