import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/rental_due_dates.dart';

/// S6 (#7): "Pagado hasta dd/MM" and "Próximo vencimiento dd/MM" from what
/// the server says, or, for prepayments not pushed yet, the next due date
/// advanced by those periods (on the charge day) minus one day.
void main() {
  CustomerRental rental({
    String? nextChargeOn = '2026-12-15',
    int? chargeDay = 15,
    int? prepaidPeriods,
    String? paidUntil,
    String? nextDueOn,
  }) => CustomerRental(
    id: 'r-1',
    customerId: 'c-1',
    productId: 'p',
    productName: 'Dispenser',
    nextChargeOn: nextChargeOn,
    chargeDay: chargeDay,
    prepaidPeriods: prepaidPeriods,
    paidUntil: paidUntil,
    nextDueOn: nextDueOn,
  );

  test('nothing prepaid: no paid until, the next due is the next charge', () {
    final d = RentalDueDates.of(rental());
    expect(d.paidUntil, isNull);
    expect(d.nextDue, '2026-12-15');
    expect(d.paidUntilText, isNull);
    expect(d.nextDueText, 'Próximo vencimiento 15/12');
  });

  test('the server\'s paid until and next due are shown as they come', () {
    final d = RentalDueDates.of(
      rental(
        prepaidPeriods: 2,
        paidUntil: '2027-02-14',
        nextDueOn: '2027-02-15',
      ),
    );
    expect(d.paidUntilText, 'Pagado hasta 14/02');
    expect(d.nextDueText, 'Próximo vencimiento 15/02');
  });

  test('3 periods not pushed yet: the next charge + 3 months, minus a day', () {
    final d = RentalDueDates.of(rental(), unpushedPeriods: 3);
    expect(d.nextDue, '2027-03-15');
    expect(d.paidUntil, '2027-03-14');
    expect(d.paidUntilText, 'Pagado hasta 14/03');
  });

  test('not pushed periods extend what the server already counts', () {
    final d = RentalDueDates.of(
      rental(
        prepaidPeriods: 2,
        paidUntil: '2027-02-14',
        nextDueOn: '2027-02-15',
      ),
      unpushedPeriods: 1,
    );
    expect(d.nextDue, '2027-03-15');
    expect(d.paidUntil, '2027-03-14');
  });

  test('the charge day keeps month ends: day 31 through February', () {
    final d = RentalDueDates.of(
      rental(nextChargeOn: '2027-01-31', chargeDay: 31),
      unpushedPeriods: 1,
    );
    expect(d.nextDue, '2027-02-28');
    expect(d.paidUntil, '2027-02-27');
    final two = RentalDueDates.of(
      rental(nextChargeOn: '2027-01-31', chargeDay: 31),
      unpushedPeriods: 2,
    );
    expect(two.nextDue, '2027-03-31');
    expect(two.paidUntil, '2027-03-30');
  });

  test('server prepaid periods without dates are derived the same way', () {
    final d = RentalDueDates.of(rental(prepaidPeriods: 1));
    expect(d.nextDue, '2027-01-15');
    expect(d.paidUntil, '2027-01-14');
  });

  test('a rental without a charge day shows nothing', () {
    final d = RentalDueDates.of(
      rental(nextChargeOn: null, chargeDay: null),
      unpushedPeriods: 2,
    );
    expect(d.paidUntilText, isNull);
    expect(d.nextDueText, isNull);
  });
}
