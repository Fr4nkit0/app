import 'package:flutter_test/flutter_test.dart';
import 'package:app/features/products/domain/low_stock_jugs.dart';
import 'package:app/features/products/domain/models/product.dart';

Product _product(String id, String name, int? available) => Product(
  id: id,
  name: name,
  unitLabel: 'u',
  price: 1000,
  available: available,
);

void main() {
  test('the threshold is 5 units', () {
    expect(lowStockThreshold, 5);
  });

  test('a jug at the threshold is low, one above it is not', () {
    final low = lowStockJugs([
      _product('a', 'Bidón 20L', 5),
      _product('b', 'Bidón 12L', 6),
    ]);

    expect(low.map((p) => p.id), ['a']);
  });

  test('a jug with no stock or oversold is low', () {
    final low = lowStockJugs([
      _product('a', 'Bidón 20L', 0),
      _product('b', 'Bidón 12L', -2),
    ]);

    expect(low.map((p) => p.id), ['a', 'b']);
  });

  test('both 20L and 12L jugs are watched, whatever the name spelling', () {
    final low = lowStockJugs([
      _product('a', 'Bidón 20L', 3),
      _product('b', 'BIDON 12 L', 1),
      _product('c', 'Bidón 20 Litros Retornable', 2),
    ]);

    expect(low.map((p) => p.id), ['a', 'b', 'c']);
  });

  test('other products are ignored even without stock', () {
    final low = lowStockJugs([
      _product('a', 'Sifón 1.5L', 0),
      _product('b', 'Soda 2L', 1),
      _product('c', 'Bidón 10 Litros', 0),
      _product('d', 'Bidón 120L', 0),
      _product('e', 'Agua 20L', 0),
    ]);

    expect(low, isEmpty);
  });

  test('a jug with unknown stock is ignored', () {
    expect(lowStockJugs([_product('a', 'Bidón 20L', null)]), isEmpty);
  });

  test('isTrackedJug tells 20L and 12L jugs apart from the rest', () {
    expect(isTrackedJug(_product('a', 'Bidón 20L', 1)), isTrue);
    expect(isTrackedJug(_product('b', 'Bidón 12L', 1)), isTrue);
    expect(isTrackedJug(_product('c', 'Sifón 1.5L', 1)), isFalse);
  });
}
