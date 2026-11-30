import 'package:flutter/foundation.dart';

@immutable
class ContainerMovement {
  const ContainerMovement({
    required this.id,
    required this.customerId,
    required this.containerType,
    required this.deliveredQuantity,
    required this.returnedQuantity,
    required this.createdAt,
    this.visitId,
    this.routeId,
    this.saleId,
    this.rentalDeliveryId,
    this.rentalStartId,
    this.rentalEndingId,
    this.rentalQuantityChangeId,
  });

  final String id;
  final String customerId;
  final String containerType; // Catalog code (ContainerType.code)
  final int deliveredQuantity;
  final int returnedQuantity;
  final DateTime createdAt;
  final String? visitId;
  final String? routeId;

  /// The sale it was delivered and returned with; null for a return
  /// without a sale.
  final String? saleId;

  /// The rental delivery it was delivered and returned with (S1); never
  /// set together with [saleId].
  final String? rentalDeliveryId;

  /// The rental whose start carries this movement to the server, with
  /// `dispenser_delivered` (S13); such a movement is never queued on its
  /// own.
  final String? rentalStartId;

  /// The rental whose ending carries this movement to the server, with
  /// `dispenser_returned` (S13); never queued on its own either.
  final String? rentalEndingId;

  /// The rental quantity change that carries this movement to the server,
  /// with `dispensers_moved` (S15); never queued on its own either.
  final String? rentalQuantityChangeId;

  /// Whether a rental start, ending or quantity change carries it instead
  /// of its own push.
  bool get isCarriedByRental =>
      rentalStartId != null ||
      rentalEndingId != null ||
      rentalQuantityChangeId != null;

  /// This movement, recorded with the sale [saleId].
  ContainerMovement withSale(String saleId) => ContainerMovement(
    id: id,
    customerId: customerId,
    containerType: containerType,
    deliveredQuantity: deliveredQuantity,
    returnedQuantity: returnedQuantity,
    createdAt: createdAt,
    visitId: visitId,
    routeId: routeId,
    saleId: saleId,
  );

  /// This movement, recorded with the rental delivery [rentalDeliveryId].
  ContainerMovement withRentalDelivery(String rentalDeliveryId) =>
      ContainerMovement(
        id: id,
        customerId: customerId,
        containerType: containerType,
        deliveredQuantity: deliveredQuantity,
        returnedQuantity: returnedQuantity,
        createdAt: createdAt,
        visitId: visitId,
        routeId: routeId,
        rentalDeliveryId: rentalDeliveryId,
      );

  /// Net change in containers at the customer's location.
  /// Positive = more containers delivered, negative = more returned.
  int get netQuantity => deliveredQuantity - returnedQuantity;
}
