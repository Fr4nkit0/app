import 'package:app/features/rentals/domain/models/rental_delivery.dart';

/// Rental deliveries: units delivered fully paid with units in favor (S1).
abstract class RentalDeliveryRepository {
  /// Writes [delivery] and its lines, takes its units from the customer's
  /// units in favor and from the truck stock, and queues it; run it inside
  /// the use case's unit of work.
  Future<void> saveDelivery(RentalDelivery delivery);

  /// The rental delivery [id], cancelled or not; null when it does not
  /// exist.
  Future<RentalDelivery?> findDelivery(String id);

  /// The rental deliveries made in the visit [visitId] (its stop's id),
  /// cancelled or not, oldest first; re-emits when one of them, its lines
  /// or its sync state changes.
  Stream<List<RentalDeliveryRecord>> watchVisitDeliveries(String visitId);

  /// Whether the server refused the delivery [id] (the notice dismissed or
  /// not): its units were already given back, so it counts nowhere.
  Future<bool> isRejected(String id);

  /// Marks [delivery] cancelled at [at], gives its units back to the
  /// customer's units in favor and to the truck, and queues the
  /// cancellation unless [queue] is false (the server already holds it);
  /// run it inside the use case's unit of work.
  Future<void> cancelDelivery(
    RentalDelivery delivery, {
    required DateTime at,
    String? reason,
    bool queue = true,
  });
}
