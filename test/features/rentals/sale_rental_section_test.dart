import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/rentals/presentation/widgets/sale_rental_section.dart';

void main() {
  final customer = Customer(
    id: 'cust-1',
    name: 'Bruno Medina',
    addresses: [],
    preferences: [],
  );
  const offer = RentalOffer(
    productId: 'rental',
    productName: 'Alquiler dispenser',
  );

  Future<void> pump(
    WidgetTester tester, {
    bool flag = true,
    List<CustomerRental> rentals = const [],
    List<RentalOffer> offers = const [offer],
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          rentalSubscriptionEnabledProvider.overrideWithValue(flag),
          customerActiveRentalsProvider.overrideWith(
            (ref, id) => Stream.value(rentals),
          ),
          rentalOffersProvider.overrideWith((ref) => Stream.value(offers)),
        ],
        child: MaterialApp(
          home: Scaffold(body: SaleRentalSection(customer: customer)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a customer without a rental can start one from the sale', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(find.text('Dar de alta el alquiler'));
    await tester.pumpAndSettle();

    // The same sheet as the profile's, with the offered product.
    expect(find.text('Producto'), findsOneWidget);
    expect(find.text('Alquiler dispenser'), findsWidgets);
  });

  testWidgets('a customer with an active rental gets no start action', (
    tester,
  ) async {
    await pump(
      tester,
      rentals: const [
        CustomerRental(
          id: 'r-1',
          customerId: 'cust-1',
          productId: 'rental',
          productName: 'Alquiler dispenser',
        ),
      ],
    );

    expect(find.text('Dar de alta el alquiler'), findsNothing);
  });

  testWidgets('no start action without offers', (tester) async {
    await pump(tester, offers: const []);

    expect(find.text('Dar de alta el alquiler'), findsNothing);
  });

  testWidgets('no start action with the rental subscription off', (
    tester,
  ) async {
    await pump(tester, flag: false);

    expect(find.text('Dar de alta el alquiler'), findsNothing);
  });
}
