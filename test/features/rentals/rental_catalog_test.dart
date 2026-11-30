import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/products/data/repositories/drift.product.repository.dart';

/// The app no longer sells the rental product (S12).
void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    for (final (id, name, rental) in [
      ('water', 'Bidón 20L', false),
      ('rental', 'Alquiler', true),
    ]) {
      await db
          .into(db.productTable)
          .insert(
            ProductTableCompanion.insert(
              productId: Value(id),
              name: name,
              price: 6500,
              isRental: Value(rental),
            ),
          );
    }
  });
  tearDown(() => db.close());

  test('the sale catalog of a customer hides rental products', () async {
    final products = await DriftProductRepository(
      db,
    ).watchProductsFor('c-1').first;

    expect(products.map((p) => p.id), ['water']);
  });
}
