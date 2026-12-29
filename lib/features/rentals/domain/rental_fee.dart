import 'package:app/features/products/data/repositories/product.repository.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';

/// The single source of truth of a rental's current fee (field test 7, S3),
/// computed as the server does: the customer's price for the rental product
/// on the day (the agreement in force, else the list price, the same rule
/// as sales, [ProductRepository.priceFor]) × the dispensers it covers. The
/// stored fee is kept only when the price cannot be resolved (the product
/// is not on the device or has no price).
class RentalFeeResolver {
  const RentalFeeResolver({
    required ProductRepository products,
    DateTime Function() now = DateTime.now,
  }) : _products = products,
       _now = now;

  final ProductRepository _products;
  final DateTime Function() _now;

  /// [rental] with its fee of one dispenser and its whole fee priced for
  /// today; [rental] as it is when the price cannot be resolved.
  Future<CustomerRental> current(CustomerRental rental) async {
    final price = await _products.priceFor(
      rental.customerId,
      rental.productId,
      day: _now(),
    );
    return priced(rental, price);
  }

  /// [current] of each of [rentals], in the same order.
  Future<List<CustomerRental>> currentAll(List<CustomerRental> rentals) =>
      Future.wait([for (final r in rentals) current(r)]);

  /// [rental] priced at [unitPrice] per dispenser; a missing or non
  /// positive price leaves it as it is (its stored fee).
  static CustomerRental priced(CustomerRental rental, int? unitPrice) =>
      unitPrice == null || unitPrice <= 0
      ? rental
      : rental.withUnitFee(unitPrice);
}
