import 'package:drift/drift.dart';

import 'package:app/core/services/database.helper.dart';

/// The stock of each product on the truck (`products.stock`): it drops
/// locally with every delivery until the next download and, like the
/// server, has no floor.
class TruckStock {
  TruckStock(this._db);

  final AppDatabase _db;

  /// Moves the stock of [productId] by [delta] (positive: back on the
  /// truck).
  Future<void> move(String productId, int delta) =>
      (_db.update(
        _db.productTable,
      )..where((t) => t.productId.equals(productId))).write(
        ProductTableCompanion.custom(
          stock: _db.productTable.stock + Variable(delta),
        ),
      );
}
