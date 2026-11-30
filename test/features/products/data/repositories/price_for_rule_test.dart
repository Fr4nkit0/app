import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/products/data/repositories/drift.product.repository.dart';

/// Probe: priceFor follows S9 (agreement in force that day on the rental
/// product, else products.price) and agrees with watchProductsFor.
void main() {
  late AppDatabase db;
  late DriftProductRepository sut;
  final day = DateTime(2026, 11, 28, 23, 59);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    sut = DriftProductRepository(db);
    for (final id in ['c-1', 'c-2']) {
      await db
          .into(db.customerTable)
          .insert(
            CustomerTableCompanion.insert(
              customerId: drift.Value(id),
              name: id,
            ),
          );
    }
    for (final (id, price, rental, enabled) in [
      ('rental', 43000, true, true),
      ('water', 6500, false, true),
      ('off', 100, true, false),
    ]) {
      await db
          .into(db.productTable)
          .insert(
            ProductTableCompanion.insert(
              productId: drift.Value(id),
              name: id,
              price: price,
              isRental: drift.Value(rental),
              enabled: drift.Value(enabled),
            ),
          );
    }
  });
  tearDown(() => db.close());

  Future<void> agreement(
    String id,
    int price, {
    String customer = 'c-1',
    String product = 'rental',
    String from = '2026-11-01',
    String? to,
    int? serverId,
    bool enabled = true,
  }) => db
      .into(db.customerAgreementTable)
      .insert(
        CustomerAgreementTableCompanion.insert(
          agreementId: drift.Value(id),
          customerId: customer,
          productId: product,
          unitPrice: price,
          validFrom: from,
          validTo: drift.Value(to),
          serverId: drift.Value(serverId),
          enabled: drift.Value(enabled),
        ),
      );

  Future<int?> price({String c = 'c-1', String p = 'rental'}) =>
      sut.priceFor(c, p, day: day);

  test(
    'list price without agreement',
    () async => expect(await price(), 43000),
  );
  test('agreement in force wins', () async {
    await agreement('a', 40000, serverId: 1);
    expect(await price(), 40000);
  });
  test('agreement valid_to == day still in force (inclusive)', () async {
    await agreement('a', 40000, to: '2026-11-28', serverId: 1);
    expect(await price(), 40000);
  });
  test('agreement valid_to the day before is not', () async {
    await agreement('a', 40000, to: '2026-11-27', serverId: 1);
    expect(await price(), 43000);
  });
  test('agreement starting tomorrow is not', () async {
    await agreement('a', 40000, from: '2026-11-29', serverId: 1);
    expect(await price(), 43000);
  });
  test('agreement starting today with a timestamp is', () async {
    await agreement('a', 40000, from: '2026-11-28T03:00:00.000Z', serverId: 1);
    expect(await price(), 40000);
  });
  test('disabled agreement ignored', () async {
    await agreement('a', 40000, enabled: false, serverId: 1);
    expect(await price(), 43000);
  });
  test('another customer agreement ignored', () async {
    await agreement('a', 40000, customer: 'c-2', serverId: 1);
    expect(await price(), 43000);
    expect(await price(c: 'c-2'), 40000);
  });
  test('agreement on another product ignored', () async {
    await agreement('a', 5000, product: 'water', serverId: 1);
    expect(await price(), 43000);
    expect(await price(p: 'water'), 5000);
  });
  test('two overlapping: latest valid_from wins, then highest id', () async {
    await agreement('a', 41000, from: '2026-11-01', serverId: 9);
    await agreement('b', 42000, from: '2026-11-10', serverId: 2);
    expect(await price(), 42000);
    await agreement('c', 39000, from: '2026-11-10', serverId: 5);
    expect(await price(), 39000);
    await agreement('d', 38000, from: '2026-11-10');
    expect(await price(), 38000);
  });
  test('disabled or unknown product gives null', () async {
    expect(await price(p: 'off'), isNull);
    expect(await price(p: 'nope'), isNull);
  });
  test('the day parameter is honoured', () async {
    await agreement('a', 40000, from: '2026-12-01', serverId: 1);
    expect(
      await sut.priceFor('c-1', 'rental', day: DateTime(2026, 12, 1)),
      40000,
    );
    expect(await price(), 43000);
  });
  test('watchProductsFor (non-rental) agrees with priceFor', () async {
    await agreement('a', 5000, product: 'water', serverId: 1);
    final list = await sut.watchProductsFor('c-1', day: day).first;
    expect(list.map((p) => p.id), ['water']);
    expect(list.single.price, await price(p: 'water'));
  });
}
