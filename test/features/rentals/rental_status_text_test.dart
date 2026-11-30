import 'package:flutter_test/flutter_test.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/presentation/widgets/rental_subscription_card.dart';

CustomerRental _rental({String? startedOn, String? nextChargeOn}) =>
    CustomerRental(
      id: 'r1',
      customerId: 'cust-1',
      productId: 'rental',
      productName: 'Alquiler',
      startedOn: startedOn,
      nextChargeOn: nextChargeOn,
    );

void main() {
  test('a dated subscription shows its next charge', () {
    final rental = _rental(startedOn: '2026-11-05', nextChargeOn: '2026-12-05');
    expect(
      RentalSubscriptionCard.statusText(rental),
      'Activo · Próximo cobro 05/12',
    );
    expect(RentalSubscriptionCard.missingDateHint(rental), isNull);
  });

  test('a subscription without a charge date says so and asks the driver '
      'to find out the payment day', () {
    final rental = _rental();
    expect(
      RentalSubscriptionCard.statusText(rental),
      'Sin día de cobro',
    );
    expect(
      RentalSubscriptionCard.missingDateHint(rental),
      'Preguntar qué día paga el alquiler',
    );
  });

  test('the fee, the charge day and the last charges (S17 c)', () {
    const rental = CustomerRental(
      id: 'r1',
      customerId: 'cust-1',
      productId: 'rental',
      productName: 'Alquiler',
      startedOn: '2026-11-05',
      nextChargeOn: '2026-12-05',
      fee: 43000,
      chargeDay: 5,
      lastCharges: [
        RentalCharge(periodStart: '2026-11-05', amount: 43000),
        RentalCharge(periodStart: '2026-10-05', amount: 41500),
      ],
    );
    expect(RentalSubscriptionCard.feeText(rental), 'Cuota \$43.000');
    expect(RentalSubscriptionCard.chargeDayText(rental), 'Día de cobro 5');
    expect(RentalSubscriptionCard.chargeText(rental.lastCharges.first),
        '05/11/2026 · \$43.000');
    expect(RentalSubscriptionCard.chargeText(rental.lastCharges.last),
        '05/10/2026 · \$41.500');
  });

  test('without fee or charge day nothing is shown for them', () {
    final rental = _rental();
    expect(RentalSubscriptionCard.feeText(rental), isNull);
    expect(RentalSubscriptionCard.chargeDayText(rental), isNull);
  });
}
