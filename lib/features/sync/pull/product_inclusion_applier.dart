import 'package:drift/drift.dart';

import '../../../core/services/database.helper.dart';
import 'pull_applier.dart';

/// Product inclusions (the rental's 4 bidones), matched by server id; a row
/// whose products are not on the device is dropped.
class ProductInclusionApplier implements PullApplier {
  ProductInclusionApplier(this._db);

  final AppDatabase _db;

  @override
  Future<void> applyChanges(
    Map<String, List<Json>> rows,
    PullContext context,
  ) => store(rows['product_inclusions'] ?? const <Json>[], context);

  /// Stores [inclusions]; the bootstrap's top-level list and the pull's
  /// entity share the shape.
  Future<void> store(List<Json> inclusions, PullContext context) async {
    for (final i in inclusions) {
      final serverId = i['id'] as int;
      final productId = await context.ids.product(i['product_id'] as int?);
      final includedId = await context.ids.product(
        i['included_product_id'] as int?,
      );
      if (productId == null || includedId == null) continue;
      final fields = ProductInclusionTableCompanion(
        productId: Value(productId),
        includedProductId: Value(includedId),
        quantity: Value(toDouble(i['quantity']).round()),
        enabled: enabledOf(i),
        serverId: Value(serverId),
      );
      final existing = await (_db.select(
        _db.productInclusionTable,
      )..where((t) => t.serverId.equals(serverId))).getSingleOrNull();
      if (existing == null) {
        await _db.into(_db.productInclusionTable).insert(fields);
      } else {
        await (_db.update(_db.productInclusionTable)
              ..where((t) => t.inclusionId.equals(existing.inclusionId)))
            .write(fields);
      }
    }
  }
}
