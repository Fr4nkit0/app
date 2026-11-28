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
      'Abono activo · próximo cargo 05/12',
    );
    expect(RentalSubscriptionCard.missingDateHint(rental), isNull);
  });

  test('a subscription without a charge date says so and asks the driver '
      'to find out the payment day', () {
    final rental = _rental();
    expect(
      RentalSubscriptionCard.statusText(rental),
      'Abono activo · sin fecha de cobro',
    );
    expect(
      RentalSubscriptionCard.missingDateHint(rental),
      'Preguntar qué día paga el abono',
    );
  });
}
