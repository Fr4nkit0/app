import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/rentals/presentation/widgets/sale_rental_section.dart';
import 'package:app/features/rentals/presentation/widgets/start_rental_sheet.dart';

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
          // What the start sheet reads to offer containers back (S6 a).
          containerTypesProvider.overrideWith((ref) => Stream.value(const [])),
          customerContainerBalancesProvider.overrideWith(
            (ref, id) => Stream.value(const []),
          ),
          // What the start sheet reads to show the first fee (S6 b).
          rentalFirstFeeProvider.overrideWith((ref, key) async => 43000),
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

  testWidgets('the sheet from the sale offers the containers the customer '
      'holds back, read from the device though nothing else on screen '
      'watches them (S6 a)', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.runAsync(() async {
      await db
          .into(db.containerTypeTable)
          .insert(
            ContainerTypeTableCompanion.insert(
              id: const drift.Value(1),
              code: 'BIDON_20L',
            ),
          );
      await db
          .into(db.customerContainerBalanceTable)
          .insert(
            CustomerContainerBalanceTableCompanion.insert(
              customerId: 'cust-1',
              containerType: 'BIDON_20L',
              quantity: const drift.Value(2),
            ),
          );
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          rentalSubscriptionEnabledProvider.overrideWithValue(true),
          customerActiveRentalsProvider.overrideWith(
            (ref, id) => Stream.value(const []),
          ),
          rentalOffersProvider.overrideWith(
            (ref) => Stream.value(const [offer]),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(body: SaleRentalSection(customer: customer)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Dar de alta el alquiler'));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    expect(find.text('Envases que devuelve'), findsOneWidget);
    expect(
      find.byKey(StartRentalSheet.returnCountKey('BIDON_20L')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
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
