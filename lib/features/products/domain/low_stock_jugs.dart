import 'package:app/core/utils/string_utils.dart';
import 'package:app/features/products/domain/models/product.dart';

/// Truck stock at or below which a tracked jug is reported as low (S7,
/// fixed by the owner at 5 units).
const lowStockThreshold = 5;

/// "20" or "12" as a whole number, so "120" or "200" do not match.
final _trackedSize = RegExp(r'(?<!\d)(20|12)(?!\d)');

/// Whether [product] is a 20L or 12L jug, the products whose truck stock the
/// driver must not run out of during the route.
///
/// Matched on the folded name ("Bidón 20L", "BIDON 12 L", "Bidón 20 Litros
/// Retornable"): the container type codes are server data with no fixed
/// value for each size.
bool isTrackedJug(Product product) {
  final name = StringUtils.removeDiacritics(product.name);
  return name.contains('bidon') && _trackedSize.hasMatch(name);
}

/// The tracked jugs among [products] whose truck stock is [lowStockThreshold]
/// or less, in the given order. A product with unknown stock is skipped.
List<Product> lowStockJugs(Iterable<Product> products) => [
  for (final product in products)
    if (isTrackedJug(product) &&
        product.available != null &&
        product.available! <= lowStockThreshold)
      product,
];
