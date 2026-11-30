import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/presentation/widgets/rental_subscription_card.dart';
import 'package:app/features/sync/pull/customer_rental_applier.dart';
import 'package:app/features/sync/pull/pull_applier.dart';

import '../sync/pull/pull_support.dart';

/// A rental covers N dispensers (S14, S15): the pull and the bootstrap bring
/// its quantity, its whole fee and the fee of one dispenser, and the card
/// shows the whole fee with how many dispensers it covers.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = memoryDatabase();
    await seedCustomer(db, id: 'cust-1', serverId: 11);
    await seedProduct(db, id: 'rental', serverId: 3);
  });
  tearDown(() => db.close());

  Json row({Map<String, Object?> extra = const {}}) => {
    'id': 80,
    'customer_id': 11,
    'product_id': 3,
    'started_on': '2026-11-05',
    'next_charge_on': '2026-12-05',
    'enabled': true,
    'fee': '129000.00',
    ...extra,
  };

  Future<CustomerRental> stored() async => (await DriftRentalRepository(
    db,
  ).watchActiveRentals('cust-1').first).single;

  group('the pull', () {
    test('stores quantity, the whole fee and unit_fee', () async {
      await CustomerRentalApplier(db).applyChanges({
        'customer_rentals': [
          row(extra: {'quantity': 3, 'unit_fee': '43000.00'}),
        ],
      }, await pullContext(db));

      final rental = await stored();
      expect(rental.quantity, 3);
      expect(rental.fee, 129000);
      expect(rental.unitFee, 43000);
    });

    test('an older server without quantity nor unit_fee leaves 1 and no '
        'unit fee', () async {
      await CustomerRentalApplier(db).applyChanges({
        'customer_rentals': [row()],
      }, await pullContext(db));

      final rental = await stored();
      expect(rental.quantity, 1);
      expect(rental.fee, 129000);
      expect(rental.unitFee, isNull);
    });

    test('a later pull updates the quantity', () async {
      final applier = CustomerRentalApplier(db);
      await applier.applyChanges({
        'customer_rentals': [
          row(extra: {'quantity': 3, 'unit_fee': '43000.00'}),
        ],
      }, await pullContext(db));
      await applier.applyChanges({
        'customer_rentals': [
          row(extra: {'quantity': 2, 'fee': '86000.00'}),
        ],
      }, await pullContext(db));

      final rental = await stored();
      expect(rental.quantity, 2);
      expect(rental.fee, 86000);
      expect(rental.unitFee, 43000);
    });
  });

  test('the bootstrap stores quantity and unit_fee too, and tolerates their '
      'absence', () async {
    await CustomerRentalApplier(db).replaceForCustomer('cust-1', [
      row(extra: {'quantity': 4, 'unit_fee': '43000.00'}),
      {...row(), 'id': 81, 'product_id': 3},
    ], await pullContext(db));

    final rows = await db.select(db.customerRentalTable).get();
    final byServer = {for (final r in rows) r.serverId: r};
    expect(byServer[80]!.quantity, 4);
    expect(byServer[80]!.unitFee, 43000);
    expect(byServer[81]!.quantity, 1);
    expect(byServer[81]!.unitFee, isNull);
  });

  group('the card', () {
    CustomerRental rental({int quantity = 1, int? fee = 43000}) =>
        CustomerRental(
          id: 'r1',
          customerId: 'cust-1',
          productId: 'rental',
          productName: 'Alquiler',
          startedOn: '2026-11-05',
          nextChargeOn: '2026-12-05',
          fee: fee,
          quantity: quantity,
        );

    test('one dispenser shows only the fee', () {
      expect(RentalSubscriptionCard.feeText(rental()), r'Cuota $43.000');
    });

    test('N dispensers show how many with the whole fee', () {
      expect(
        RentalSubscriptionCard.feeText(rental(quantity: 3, fee: 129000)),
        r'3 dispensers · Cuota $129.000',
      );
      expect(
        RentalSubscriptionCard.feeText(rental(quantity: 3, fee: null)),
        '3 dispensers',
      );
      expect(RentalSubscriptionCard.feeText(rental(fee: null)), isNull);
    });

    testWidgets('renders "3 dispensers · Cuota \$129.000"', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: RentalSubscriptionCard(
              rentals: [rental(quantity: 3, fee: 129000)],
              units: const [],
              onEnd: (_) {},
            ),
          ),
        ),
      );

      expect(find.text(r'3 dispensers · Cuota $129.000'), findsOneWidget);
    });
  });
}
