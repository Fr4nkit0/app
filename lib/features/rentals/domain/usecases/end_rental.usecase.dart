import 'package:uuid/uuid.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/rentals/data/repositories/rental.repository.dart';
import 'package:app/features/rentals/domain/models/rental_end_reason.dart';

String _uuidV4() => const Uuid().v4();

/// The driver ends a customer's rental with a reason (S12, S13) and says
/// how many of its dispensers came back (S16 c, S15: 0 up to the ones it
/// covers): when some did, a normal container return of that many of the
/// rental's container type is recorded in the same unit of work, so custody
/// and the truck move like any return. The ending travels on its own; the
/// server rejecting it rolls back only the ending.
///
/// With [carryDispenser] (rental deliveries on), the return travels with the
/// ending itself (`dispensers_returned`, S13, S15): it is recorded linked to
/// the rental, never queued on its own, and a rejected ending takes it
/// back.
///
/// The return carries today's route (field test 5, S17), so the truck count
/// takes it in also when the ending is made from the profile without a
/// visit; the route stays on the device.
class EndRentalUseCase {
  EndRentalUseCase(
    this._repo, {
    required InventoryRepository inventory,
    bool carryDispenser = false,
    required TransactionRunner transaction,
    DateTime Function()? now,
    String Function() newId = _uuidV4,
  }) : _inventory = inventory,
       _carryDispenser = carryDispenser,
       _transaction = transaction,
       _now = now ?? DateTime.now,
       _newId = newId;

  final RentalRepository _repo;
  final InventoryRepository _inventory;
  final bool _carryDispenser;
  final TransactionRunner _transaction;
  final DateTime Function() _now;
  final String Function() _newId;

  static const unknownDispenser =
      'No se encontró el envase del dispenser en el catálogo. Sincronizá y '
      'reintentá.';
  static String dispensersReturnedOutOfRange(int quantity) =>
      'Pueden volver de 0 a $quantity dispensers.';

  /// An ending made in a visit ([visitId], the stop being visited) is
  /// linked to it, and so is the dispenser return (S12 d).
  ///
  /// Throws [ValidationFailure] when [reason] is [RentalEndReason.other]
  /// without [otherText], when [dispensersReturned] is outside 0..the
  /// dispensers the rental covers, or when some came back and the rental's
  /// container type is unknown on the device.
  Future<void> execute({
    required String rentalId,
    required RentalEndReason reason,
    String? otherText,
    required int dispensersReturned,
    String? visitId,
  }) async {
    final text = reason.reasonText(otherText);
    if (text == null) {
      throw const ValidationFailure('Escribí el motivo de la baja.');
    }
    // An unknown rental is refused by the ending itself.
    final covered = (await _repo.findRental(rentalId))?.quantity ?? 1;
    if (dispensersReturned < 0 || dispensersReturned > covered) {
      throw ValidationFailure(dispensersReturnedOutOfRange(covered));
    }
    final at = _now();
    // The ending, the return and their queue entries land together or not
    // at all.
    await _transaction(() async {
      await _repo.endRental(rentalId, reason: text, at: at, visitId: visitId);
      if (dispensersReturned == 0) return;
      final containerType = await _repo.rentalContainerType(rentalId);
      if (containerType == null) {
        throw const ValidationFailure(unknownDispenser);
      }
      final rental = await _repo.findRental(rentalId);
      final routeId = await _inventory.todayRouteId(at);
      await _inventory.recordContainerMovement(
        ContainerMovement(
          id: _newId(),
          customerId: rental!.customerId,
          containerType: containerType,
          deliveredQuantity: 0,
          returnedQuantity: dispensersReturned,
          createdAt: at,
          visitId: visitId,
          routeId: routeId,
          rentalEndingId: _carryDispenser ? rentalId : null,
        ),
      );
    });
  }
}
