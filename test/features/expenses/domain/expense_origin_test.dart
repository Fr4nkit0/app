import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/expenses/domain/models/driver_expense.dart';

void main() {
  test('the server origin is read regardless of case; absent is the '
      "driver's", () {
    expect(ExpenseOrigin.fromWire('OFFICE'), ExpenseOrigin.office);
    expect(ExpenseOrigin.fromWire('office'), ExpenseOrigin.office);
    expect(ExpenseOrigin.fromWire('DRIVER'), ExpenseOrigin.driver);
    expect(ExpenseOrigin.fromWire(null), ExpenseOrigin.driver);
  });
}
