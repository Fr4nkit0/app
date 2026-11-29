import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/sync/pull/customer_rental_applier.dart';
import 'package:app/features/sync/pull/product_applier.dart';
import 'package:app/features/sync/pull/product_credit_applier.dart';
import 'package:app/features/sync/pull/product_inclusion_applier.dart';
import 'package:app/features/sync/sync_service.dart';

import '../../support/fake_http_adapter.dart';
import '../sync/pull/pull_support.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = memoryDatabase();
    await seedCustomer(db, id: 'cust-1', serverId: 11);
    await seedProduct(db, id: 'water', serverId: 1);
    await seedProduct(db, id: 'rental', serverId: 3);
  });
  tearDown(() => db.close());

  group('products.is_rental (S3, S14)', () {
    final row = {
      'id': 3,
      'name': 'Alquiler',
      'price': '43000.00',
      'is_rental': true,
    };

    test('is stored when the flag is on', () async {
      await ProductApplier(db, readsRental: true).applyChanges({
        'products': [row],
      }, await pullContext(db));

      final product = await (db.select(
        db.productTable,
      )..where((t) => t.productId.equals('rental'))).getSingle();
      expect(product.isRental, isTrue);
    });

    test('is ignored when the flag is off', () async {
      await ProductApplier(db).applyChanges({
        'products': [row],
      }, await pullContext(db));

      final product = await (db.select(
        db.productTable,
      )..where((t) => t.productId.equals('rental'))).getSingle();
      expect(product.isRental, isFalse);
    });
  });

  test('product_inclusions are stored by server id with local products', () async {
    final applier = ProductInclusionApplier(db);
    await applier.applyChanges({
      'product_inclusions': [
        {
          'id': 50,
          'product_id': 3,
          'included_product_id': 1,
          'quantity': 4,
          'enabled': true,
        },
        // Unknown product: dropped.
        {'id': 51, 'product_id': 99, 'included_product_id': 1, 'quantity': 2},
      ],
    }, await pullContext(db));
    // The same row again updates it.
    await applier.applyChanges({
      'product_inclusions': [
        {
          'id': 50,
          'product_id': 3,
          'included_product_id': 1,
          'quantity': 5,
          'enabled': false,
        },
      ],
    }, await pullContext(db));

    final rows = await db.select(db.productInclusionTable).get();
    expect(rows, hasLength(1));
    expect(rows.single.serverId, 50);
    expect(rows.single.productId, 'rental');
    expect(rows.single.includedProductId, 'water');
    expect(rows.single.quantity, 5);
    expect(rows.single.enabled, isFalse);
  });

  test('customer_product_credits replace the local units, negative too', () async {
    final applier = ProductCreditApplier(db);
    await applier.applyChanges({
      'customer_product_credits': [
        {
          'id': 70,
          'customer_id': 11,
          'product_id': 1,
          'balance': 4,
          'last_movement_id': 900,
        },
        {'id': 71, 'customer_id': 99, 'product_id': 1, 'balance': 4},
      ],
    }, await pullContext(db));
    var row = await db.select(db.customerProductCreditTable).getSingle();
    expect(row.customerId, 'cust-1');
    expect(row.productId, 'water');
    expect(row.balance, 4);
    expect(row.lastMovementId, 900);
    expect(row.serverId, 70);

    await applier.applyChanges({
      'customer_product_credits': [
        {
          'id': 70,
          'customer_id': 11,
          'product_id': 1,
          'balance': -1,
          'last_movement_id': 901,
        },
      ],
    }, await pullContext(db));
    row = await db.select(db.customerProductCreditTable).getSingle();
    expect(row.balance, -1);
    expect(row.lastMovementId, 901);
  });

  test('an active rental without a charge date is stored with null dates', () async {
    await CustomerRentalApplier(db).applyChanges({
      'customer_rentals': [
        {
          'id': 81,
          'customer_id': 11,
          'product_id': 3,
          'started_on': null,
          'next_charge_on': null,
          'enabled': true,
          'ended_at': null,
          'end_reason': null,
          'activated_at': '2026-11-28T13:00:00.000000Z',
        },
      ],
    }, await pullContext(db));
    final rental = await db.select(db.customerRentalTable).getSingle();
    expect(rental.serverId, 81);
    expect(rental.enabled, isTrue);
    expect(rental.startedOn, isNull);
    expect(rental.nextChargeOn, isNull);
  });

  test('customer_rentals are stored and updated by server id', () async {
    final applier = CustomerRentalApplier(db);
    await applier.applyChanges({
      'customer_rentals': [
        {
          'id': 80,
          'customer_id': 11,
          'product_id': 3,
          'started_on': '2026-11-05',
          'next_charge_on': '2026-12-05',
          'enabled': true,
          'ended_at': null,
          'end_reason': null,
          'activated_at': '2026-11-05T13:00:00.000000Z',
        },
      ],
    }, await pullContext(db));
    var rental = await db.select(db.customerRentalTable).getSingle();
    expect(rental.serverId, 80);
    expect(rental.customerId, 'cust-1');
    expect(rental.productId, 'rental');
    expect(rental.startedOn, '2026-11-05');
    expect(rental.nextChargeOn, '2026-12-05');
    expect(rental.enabled, isTrue);
    expect(rental.endedAt, isNull);
    expect(rental.activatedAt!.toUtc(), DateTime.utc(2026, 11, 5, 13));

    await applier.applyChanges({
      'customer_rentals': [
        {
          'id': 80,
          'customer_id': 11,
          'product_id': 3,
          'started_on': '2026-11-05',
          'next_charge_on': null,
          'enabled': false,
          'ended_at': '2026-11-20T15:00:00.000000Z',
          'end_reason': 'Se mudó',
        },
      ],
    }, await pullContext(db));
    rental = await db.select(db.customerRentalTable).getSingle();
    expect(rental.enabled, isFalse);
    expect(rental.nextChargeOn, isNull);
    expect(rental.endedAt!.toUtc(), DateTime.utc(2026, 11, 20, 15));
    expect(rental.endReason, 'Se mudó');
  });

  test('customer_rentals bring the fee, the charge day and the last charges '
      'as whole pesos (S17 c)', () async {
    await CustomerRentalApplier(db).applyChanges({
      'customer_rentals': [
        {
          'id': 80,
          'customer_id': 11,
          'product_id': 3,
          'started_on': '2026-11-05',
          'next_charge_on': '2026-12-05',
          'enabled': true,
          'fee': '43000.00',
          'charge_day': 5,
          'last_charges': [
            {'period_start': '2026-11-05', 'amount': '43000.00'},
            {'period_start': '2026-10-05', 'amount': '41500.50'},
          ],
        },
      ],
    }, await pullContext(db));

    final rental = (await DriftRentalRepository(
      db,
    ).watchActiveRentals('cust-1').first).single;
    expect(rental.fee, 43000);
    expect(rental.chargeDay, 5);
    expect(rental.lastCharges, const [
      RentalCharge(periodStart: '2026-11-05', amount: 43000),
      RentalCharge(periodStart: '2026-10-05', amount: 41501),
    ]);
  });

  test('an undated rental has no charge day, and an older server without '
      'the new fields stores none', () async {
    await CustomerRentalApplier(db).applyChanges({
      'customer_rentals': [
        {
          'id': 81,
          'customer_id': 11,
          'product_id': 3,
          'started_on': null,
          'next_charge_on': null,
          'enabled': true,
          'fee': '43000.00',
          'charge_day': null,
          'last_charges': <Object>[],
        },
        {
          'id': 82,
          'customer_id': 11,
          'product_id': 1,
          'started_on': '2026-11-05',
          'next_charge_on': '2026-12-05',
          'enabled': true,
        },
      ],
    }, await pullContext(db));

    final rentals = await DriftRentalRepository(
      db,
    ).watchActiveRentals('cust-1').first;
    final undated = rentals.singleWhere((r) => r.productId == 'rental');
    expect(undated.fee, 43000);
    expect(undated.chargeDay, isNull);
    expect(undated.lastCharges, isEmpty);
    final older = rentals.singleWhere((r) => r.productId == 'water');
    expect(older.fee, isNull);
    expect(older.chargeDay, isNull);
    expect(older.lastCharges, isEmpty);
  });

  test('last_charges keep the newest 3 in the order sent', () async {
    await CustomerRentalApplier(db).applyChanges({
      'customer_rentals': [
        {
          'id': 80,
          'customer_id': 11,
          'product_id': 3,
          'started_on': '2026-08-05',
          'next_charge_on': '2026-12-05',
          'enabled': true,
          'last_charges': [
            {'period_start': '2026-11-05', 'amount': '43000.00'},
            {'period_start': '2026-10-05', 'amount': '43000.00'},
            {'period_start': '2026-09-05', 'amount': '40000.00'},
            {'period_start': '2026-08-05', 'amount': '40000.00'},
          ],
        },
      ],
    }, await pullContext(db));

    final rental = (await DriftRentalRepository(
      db,
    ).watchActiveRentals('cust-1').first).single;
    expect([for (final c in rental.lastCharges) c.periodStart], [
      '2026-11-05',
      '2026-10-05',
      '2026-09-05',
    ]);
  });

  group('SyncService', () {
    Map<String, dynamic> pullData() => {
      'products': [
        {'id': 3, 'name': 'Alquiler', 'price': 43000, 'is_rental': true},
      ],
      'product_inclusions': [
        {'id': 50, 'product_id': 3, 'included_product_id': 1, 'quantity': 4},
      ],
      'customer_product_credits': [
        {'id': 70, 'customer_id': 11, 'product_id': 1, 'balance': 4},
      ],
      'customer_rentals': [
        {
          'id': 80,
          'customer_id': 11,
          'product_id': 3,
          'started_on': '2026-11-05',
          'next_charge_on': '2026-12-05',
          'enabled': true,
        },
      ],
    };

    SyncService service({required bool flag}) {
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
        ..httpClientAdapter = FakeHttpAdapter(
          (_) => FakeHttpAdapter.json(200, {
            'data': pullData(),
            'meta': {
              'page': 1,
              'is_last_page': true,
              'until': '2026-11-28T13:00:00+00:00',
              'cursor': '2026-11-28T12:59:55+00:00',
            },
          }),
        );
      return SyncService(dio, db, rentalSubscription: flag);
    }

    test('a pull stores the rental entities with the flag on', () async {
      await service(flag: true).pull();

      expect(await db.select(db.productInclusionTable).get(), hasLength(1));
      expect(
        (await db.select(db.customerProductCreditTable).getSingle()).balance,
        4,
      );
      expect(await db.select(db.customerRentalTable).get(), hasLength(1));
      final rental = await (db.select(
        db.productTable,
      )..where((t) => t.serverId.equals(3))).getSingle();
      expect(rental.isRental, isTrue);
    });

    test('a pull ignores them with the flag off', () async {
      await service(flag: false).pull();

      expect(await db.select(db.productInclusionTable).get(), isEmpty);
      expect(await db.select(db.customerProductCreditTable).get(), isEmpty);
      expect(await db.select(db.customerRentalTable).get(), isEmpty);
      final rental = await (db.select(
        db.productTable,
      )..where((t) => t.serverId.equals(3))).getSingle();
      expect(rental.isRental, isFalse);
    });

    test('a bootstrap without the rental entities stores none of them', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
        ..httpClientAdapter = FakeHttpAdapter(
          (_) => FakeHttpAdapter.json(200, {
            'data': {
              'products': [
                {'id': 1, 'name': 'Bidón 20L', 'price': 6500},
              ],
              'customers': [
                {'id': 11, 'name': 'Ana'},
              ],
              'server_time': '2026-11-28T12:00:00+00:00',
            },
          }),
        );
      await SyncService(dio, db, rentalSubscription: true).bootstrap();

      expect(await db.select(db.customerRentalTable).get(), isEmpty);
      expect(await db.select(db.customerProductCreditTable).get(), isEmpty);
    });

    test('a bootstrap stores the rentals and units nested in each customer '
        'and the top-level inclusions', () async {
      // A rental of the customer the bootstrap no longer lists goes away.
      await db
          .into(db.customerRentalTable)
          .insert(
            CustomerRentalTableCompanion.insert(
              customerId: 'cust-1',
              productId: 'water',
              startedOn: const Value('2025-01-01'),
              serverId: const Value(79),
            ),
          );
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
        ..httpClientAdapter = FakeHttpAdapter(
          (_) => FakeHttpAdapter.json(200, {
            'data': {
              'products': [
                {'id': 1, 'name': 'Bidón 20L', 'price': 6500},
                {'id': 3, 'name': 'Alquiler', 'price': 43000, 'is_rental': true},
              ],
              'product_inclusions': [
                {
                  'id': 50,
                  'product_id': 3,
                  'included_product_id': 1,
                  'quantity': 4,
                  'enabled': true,
                },
              ],
              'customers': [
                {
                  'id': 11,
                  'name': 'Ana',
                  'rentals': [
                    {
                      'id': 80,
                      'customer_id': 11,
                      'product_id': 3,
                      'started_on': '2026-11-05',
                      'next_charge_on': '2026-12-05',
                      'enabled': true,
                      'ended_at': null,
                      'end_reason': null,
                      'activated_at': '2026-11-05T13:00:00.000000Z',
                      'fee': '43000.00',
                      'charge_day': 5,
                      'last_charges': [
                        {'period_start': '2026-11-05', 'amount': '43000.00'},
                      ],
                    },
                    {
                      'id': 81,
                      'customer_id': 11,
                      'product_id': 1,
                      'started_on': '2026-01-05',
                      'next_charge_on': null,
                      'enabled': false,
                      'ended_at': '2026-06-01T10:00:00.000000Z',
                      'end_reason': 'Dejó de pagar',
                      'activated_at': null,
                    },
                  ],
                  'product_credits': [
                    {
                      'id': 70,
                      'customer_id': 11,
                      'product_id': 1,
                      'balance': 4,
                      'last_movement_id': 900,
                    },
                  ],
                },
              ],
              'server_time': '2026-11-28T12:00:00+00:00',
            },
          }),
        );
      await SyncService(dio, db, rentalSubscription: true).bootstrap();

      final rentals = await (db.select(
        db.customerRentalTable,
      )..orderBy([(t) => OrderingTerm.asc(t.serverId)])).get();
      expect(rentals.map((r) => r.serverId), [80, 81]);
      expect(rentals.first.productId, 'rental');
      expect(rentals.first.enabled, isTrue);
      expect(rentals.first.activatedAt!.toUtc(), DateTime.utc(2026, 11, 5, 13));
      expect(rentals.first.fee, 43000);
      expect(rentals.first.chargeDay, 5);
      final shown = (await DriftRentalRepository(
        db,
      ).watchActiveRentals('cust-1').first).single;
      expect(shown.lastCharges, const [
        RentalCharge(periodStart: '2026-11-05', amount: 43000),
      ]);
      expect(rentals.last.enabled, isFalse);
      expect(rentals.last.endedAt!.toUtc(), DateTime.utc(2026, 6, 1, 10));
      expect(rentals.last.endReason, 'Dejó de pagar');
      final credit = await db.select(db.customerProductCreditTable).getSingle();
      expect(credit.balance, 4);
      expect(credit.productId, 'water');
      expect(credit.serverId, 70);
      final inclusion = await db.select(db.productInclusionTable).getSingle();
      expect(inclusion.productId, 'rental');
      expect(inclusion.includedProductId, 'water');
      expect(inclusion.quantity, 4);
    });

    test('a bootstrap with empty lists clears the customer\'s rentals and '
        'units', () async {
      await db
          .into(db.customerProductCreditTable)
          .insert(
            CustomerProductCreditTableCompanion.insert(
              customerId: 'cust-1',
              productId: 'water',
              balance: const Value(3),
              serverId: const Value(70),
            ),
          );
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
        ..httpClientAdapter = FakeHttpAdapter(
          (_) => FakeHttpAdapter.json(200, {
            'data': {
              'products': [
                {'id': 1, 'name': 'Bidón 20L', 'price': 6500},
              ],
              'customers': [
                {
                  'id': 11,
                  'name': 'Ana',
                  'rentals': <Object>[],
                  'product_credits': <Object>[],
                },
              ],
              'server_time': '2026-11-28T12:00:00+00:00',
            },
          }),
        );
      await SyncService(dio, db, rentalSubscription: true).bootstrap();

      expect(await db.select(db.customerProductCreditTable).get(), isEmpty);
    });

    test('a bootstrap with the flag off ignores them', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
        ..httpClientAdapter = FakeHttpAdapter(
          (_) => FakeHttpAdapter.json(200, {
            'data': {
              'products': [
                {'id': 3, 'name': 'Alquiler', 'price': 43000, 'is_rental': true},
              ],
              'product_inclusions': [
                {'id': 50, 'product_id': 3, 'included_product_id': 1, 'quantity': 4},
              ],
              'customers': [
                {
                  'id': 11,
                  'name': 'Ana',
                  'rentals': [
                    {
                      'id': 80,
                      'customer_id': 11,
                      'product_id': 3,
                      'started_on': '2026-11-05',
                      'next_charge_on': '2026-12-05',
                      'enabled': true,
                    },
                  ],
                  'product_credits': [
                    {'id': 70, 'customer_id': 11, 'product_id': 1, 'balance': 4},
                  ],
                },
              ],
              'server_time': '2026-11-28T12:00:00+00:00',
            },
          }),
        );
      await SyncService(dio, db).bootstrap();

      expect(await db.select(db.customerRentalTable).get(), isEmpty);
      expect(await db.select(db.customerProductCreditTable).get(), isEmpty);
      expect(await db.select(db.productInclusionTable).get(), isEmpty);
      final rental = await (db.select(
        db.productTable,
      )..where((t) => t.serverId.equals(3))).getSingle();
      expect(rental.isRental, isFalse);
    });
  });
}
