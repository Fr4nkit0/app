import 'package:app/features/products/domain/models/product.dart';

abstract class ProductRepository {
  Stream<List<Product>> watchAllProducts();

  /// Enabled products priced for [customerId]: the price of the agreement
  /// in force on [day] (today by default) when there is one, the list price
  /// otherwise.
  Stream<List<Product>> watchProductsFor(String customerId, {DateTime? day});

  /// The price [customerId] pays for [productId] on [day] (today by
  /// default), with the same rule as [watchProductsFor]: the agreement in
  /// force, else the list price. Rental products included (their monthly
  /// fee, S9). Null when [productId] is not an enabled product here.
  Future<int?> priceFor(String customerId, String productId, {DateTime? day});
}
