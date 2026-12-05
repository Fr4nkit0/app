import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:app/features/products/data/repositories/drift.product.repository.dart';
import 'package:app/features/products/domain/low_stock_jugs.dart';
import 'package:app/features/products/domain/models/product.dart';

final productListProvider = StreamProvider<List<Product>>((ref) {
  return ref.watch(driftProductRepositoryProvider).watchAllProducts();
});

/// The 20L/12L jugs whose truck stock is low (S7); empty while the
/// products load or fail to load.
final lowStockJugsProvider = Provider<List<Product>>((ref) {
  final products = ref.watch(productListProvider).value;
  return products == null ? const [] : lowStockJugs(products);
});

/// Products priced for one customer (agreement in force or list price).
final customerProductListProvider =
    StreamProvider.family<List<Product>, String>((ref, customerId) {
      return ref
          .watch(driftProductRepositoryProvider)
          .watchProductsFor(customerId);
    });
