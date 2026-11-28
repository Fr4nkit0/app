import 'package:app/core/errors/domain_failure.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/models/units_in_favor.dart';

/// The customer's rental subscriptions and units in favor on the device.
abstract class RentalRepository {
  /// The active subscriptions of [customerId].
  Stream<List<CustomerRental>> watchActiveRentals(String customerId);

  /// The units in favor of [customerId], one per product.
  Stream<List<UnitsInFavor>> watchUnitsInFavor(String customerId);

  /// Marks the active subscription [rentalId] ended at [at] with [reason]
  /// and queues the ending for the server; run it inside the use case's
  /// unit of work. Throws [NotFoundFailure] when it is not active.
  Future<void> endRental(
    String rentalId, {
    required String reason,
    required DateTime at,
  });
}
