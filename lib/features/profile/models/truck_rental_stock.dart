import 'package:flutter/foundation.dart';

import 'package:app/features/inventory/domain/models/truck_containers.dart';

/// The rentals the driver can still start from today's truck (field test
/// 5, S16): the dispensers of one rental container type the office loaded
/// and what is left after the route's deliveries and returns. A rental
/// product never enters the truck stock; its dispenser travels as a
/// container load (L8).
@immutable
class TruckRentalStock {
  const TruckRentalStock({
    required this.containerType,
    required this.label,
    required this.truck,
    this.productIds = const {},
  });

  /// Catalog code of the dispenser the rental lends.
  final String containerType;

  /// What the driver reads: the dispenser's catalog description, else the
  /// rental product's name.
  final String label;

  /// Dispensers loaded and left; [TruckContainers.remaining] is the number
  /// of rentals still available to start.
  final TruckContainers truck;

  /// Rental products that lend this dispenser; their truck load row shows
  /// [TruckContainers.remaining] instead of a stock they never have.
  final Set<String> productIds;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TruckRentalStock &&
          other.containerType == containerType &&
          other.label == label &&
          other.truck == truck &&
          setEquals(other.productIds, productIds);

  @override
  int get hashCode => Object.hash(
    containerType,
    label,
    truck,
    Object.hashAllUnordered(productIds),
  );

  @override
  String toString() =>
      'TruckRentalStock(containerType: $containerType, label: $label, '
      'truck: $truck, productIds: $productIds)';
}
