import 'package:app/core/errors/domain_failure.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/domain/models/units_in_favor.dart';

/// The customer's rental subscriptions and units in favor on the device.
abstract class RentalRepository {
  /// The active subscriptions of [customerId], again whenever they, the
  /// products or the customer's agreements change (the agreements price
  /// their fee, field test 7 S3).
  Stream<List<CustomerRental>> watchActiveRentals(String customerId);

  /// The units in favor of [customerId], one per product.
  Stream<List<UnitsInFavor>> watchUnitsInFavor(String customerId);

  /// The products the active rentals of [customerId] include (the
  /// bidones), by local id; empty without one (S6 D5).
  Stream<Set<String>> watchIncludedProducts(String customerId);

  /// Every customer with an active rental, by id, with the units in favor
  /// they hold (all products added up; below zero when they owe units).
  Stream<Map<String, int>> watchActiveRentalUnits();

  /// The rental [rentalId], active or not; null when it is not on the
  /// device.
  Future<CustomerRental?> findRental(String rentalId);

  /// Catalog code of the container the rental [rentalId] lends (its
  /// product's container type, the Frío y Calor dispenser); null when the
  /// rental or the type is unknown on the device.
  Future<String?> rentalContainerType(String rentalId);

  /// Catalog codes of the containers the active rentals of [customerId]
  /// lend (the Frío y Calor dispenser): they only come back with the
  /// ending, never with a loose return (S12 b). Empty without one.
  Future<Set<String>> lentContainerTypes(String customerId);

  /// [lentContainerTypes], again on every change.
  Stream<Set<String>> watchLentContainerTypes(String customerId);

  /// Marks the active subscription [rentalId] ended at [at] with [reason]
  /// and queues the ending for the server, linked to the [visitId] it was
  /// made in (S12 d); run it inside the use case's unit of work. Throws
  /// [NotFoundFailure] when it is not active.
  Future<void> endRental(
    String rentalId, {
    required String reason,
    required DateTime at,
    String? visitId,
  });

  /// The enabled rental products the driver can start, with their container
  /// type and inclusion.
  Stream<List<RentalOffer>> watchRentalOffers();

  /// The offer of the rental product [productId]; null when it is not an
  /// enabled rental product on the device.
  Future<RentalOffer?> findOffer(String productId);

  /// Whether [customerId] holds an active rental of [productId].
  Future<bool> hasActiveRental(String customerId, String productId);

  /// Records a new active rental of [productId] for [customerId] started on
  /// [startedOn] (first charge [nextChargeOn]), credits the units its
  /// inclusion leaves in favor, and queues the start for the server with
  /// [at] and the [visitId] it was made in; returns the rental's local id.
  /// A [firstFee] (the whole fee, [unitFee] × [quantity]) is kept as the
  /// rental's fee and charged to the customer account now, as the server
  /// does when it accepts the start (S9); null charges nothing locally. The
  /// rental covers [quantity] dispensers (S14): its inclusion is credited
  /// that many times. Run it inside the use case's unit of work.
  Future<String> startRental({
    required String customerId,
    required String productId,
    required String startedOn,
    required String nextChargeOn,
    required DateTime at,
    String? visitId,
    int? firstFee,
    int quantity = 1,
    int? unitFee,
  });

  /// Changes how many dispensers the active rental [rentalId] covers to
  /// [quantity] (S14, S15), at once on the device, and queues the change
  /// for the server with [at], the [dispensersMoved] now and the [visitId]
  /// they moved in; returns the change's id, which links the dispenser
  /// movement it carries. Nothing is charged: the new fee runs from the
  /// next charge (a rental the server knows shows it at once, its fee of
  /// one × [quantity]). Run it inside the use case's unit of work. Throws
  /// [NotFoundFailure] when the rental is not active.
  Future<String> changeRentalQuantity(
    String rentalId, {
    required int quantity,
    required int dispensersMoved,
    required DateTime at,
    String? visitId,
  });

  /// Loads the charge day [chargeOn] ('YYYY-MM-DD') of the active undated
  /// rental [rentalId], with the next charge it leaves ([nextChargeOn]),
  /// and queues it for the server. Throws [NotFoundFailure] when it is not
  /// active and [ValidationFailure] when it already has a charge day.
  Future<void> scheduleRental(
    String rentalId, {
    required String chargeOn,
    required String nextChargeOn,
  });
}
