import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/rentals/domain/rental_summary.dart';

/// The rental summary of the stop cards and the visit (S16 a).
void main() {
  test('units in favor and debt', () {
    expect(
      rentalSummaryText(units: 3, debt: 43000),
      'Alquiler · 3 bidones a favor · debe \$43.000',
    );
  });

  test('a zero part is left out', () {
    expect(rentalSummaryText(units: 3, debt: 0), 'Alquiler · 3 bidones a favor');
    expect(rentalSummaryText(units: 0, debt: 500), 'Alquiler · debe \$500');
    expect(rentalSummaryText(units: 0, debt: 0), 'Alquiler');
  });

  test('credit in favor (negative balance) is not debt', () {
    expect(rentalSummaryText(units: 2, debt: -800), 'Alquiler · 2 bidones a favor');
  });

  test('below zero units the customer owes bidones', () {
    expect(
      rentalSummaryText(units: -2, debt: 1500),
      'Alquiler · Debe 2 bidones · debe \$1.500',
    );
    expect(rentalSummaryText(units: -1, debt: 0), 'Alquiler · Debe 1 bidón');
  });

  test('one unit is singular', () {
    expect(rentalSummaryText(units: 1, debt: 0), 'Alquiler · 1 bidón a favor');
  });
}
