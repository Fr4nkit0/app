import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/rentals/data/repositories/rental.repository.dart';
import 'package:app/features/rentals/domain/usecases/start_rental.usecase.dart';

String _uuidV4() => const Uuid().v4();

/// The driver changes how many dispensers an active rental covers (S14,
/// S15), in one unit of work: the rental's quantity changes at once, the
/// change is queued for the server (`customer_rental_quantity_changes`)
/// and the dispensers delivered (up) or taken back (down) now are a
/// container movement carried by the change, never queued on its own.
/// Nothing is charged: the new fee (one dispenser's fee × the new
/// quantity) runs from the next charge, with no proration.
///
/// The movement carries today's route (field test 5, S17), so the truck
/// count takes it in also when the change is made from the profile without
/// a visit; the route stays on the device.
///
/// Only with [enabled] (RENTAL_DELIVERIES, the server deploy of S15).
class ChangeRentalQuantityUseCase {
  ChangeRentalQuantityUseCase(
    this._rentals, {
    required InventoryRepository inventory,
    bool enabled = false,
    required TransactionRunner transaction,
    DateTime Function()? now,
    String Function() newId = _uuidV4,
  }) : _inventory = inventory,
       _enabled = enabled,
       _transaction = transaction,
       _now = now ?? DateTime.now,
       _newId = newId;

  final RentalRepository _rentals;
  final InventoryRepository _inventory;
  final bool _enabled;
  final TransactionRunner _transaction;
  final DateTime Function() _now;
  final String Function() _newId;

  /// The server's own wording for a change to the quantity it has.
  static const sameQuantity = 'El alquiler ya tiene esa cantidad.';
  static String movedOutOfRange(int max) =>
      'Se mueven de 0 a ${StartRentalUseCase.dispensersPhrase(max)}.';
  static const unknownDispenser =
      'No se encontró el envase del dispenser en el catálogo. Sincronizá y '
      'reintentá.';

  /// The most dispensers a change from [current] to [quantity] can move
  /// now: the whole difference going up; going down, no more than the
  /// [held] dispensers of the rental's type the customer has.
  static int maxMoved(int current, int quantity, int held) {
    final diff = (quantity - current).abs();
    return quantity > current ? diff : math.max(0, math.min(diff, held));
  }

  /// Changes the active rental [rentalId] to [quantity] and moves
  /// [dispensersMoved] now, linked to the [visitId] it is made in.
  ///
  /// Throws [NotFoundFailure] when the rental is not active, and
  /// [ValidationFailure] when not [enabled], [quantity] is outside
  /// 1..[StartRentalUseCase.maxQuantity] or the same it covers,
  /// [dispensersMoved] is outside 0..[maxMoved], or dispensers move and the
  /// rental's container type is unknown on the device.
  Future<void> execute({
    required String rentalId,
    required int quantity,
    required int dispensersMoved,
    String? visitId,
  }) async {
    if (!_enabled) {
      throw const ValidationFailure(StartRentalUseCase.quantityNeedsServer);
    }
    if (quantity < 1 || quantity > StartRentalUseCase.maxQuantity) {
      throw const ValidationFailure(StartRentalUseCase.quantityOutOfRange);
    }
    final rental = await _rentals.findRental(rentalId);
    if (rental == null ||
        !await _rentals.hasActiveRental(rental.customerId, rental.productId)) {
      throw const NotFoundFailure('alquiler activo');
    }
    if (quantity == rental.quantity) {
      throw const ValidationFailure(sameQuantity);
    }
    final containerType = await _rentals.rentalContainerType(rentalId);
    final held = containerType == null
        ? 0
        : (await _inventory.watchContainerBalances(rental.customerId).first)
              .where((b) => b.containerType == containerType)
              .fold<int>(0, (sum, b) => sum + b.quantity);
    final max = maxMoved(rental.quantity, quantity, held);
    if (dispensersMoved < 0 || dispensersMoved > max) {
      throw ValidationFailure(movedOutOfRange(max));
    }
    if (dispensersMoved > 0 && containerType == null) {
      throw const ValidationFailure(unknownDispenser);
    }

    final at = _now();
    final up = quantity > rental.quantity;
    await _transaction(() async {
      final changeId = await _rentals.changeRentalQuantity(
        rentalId,
        quantity: quantity,
        dispensersMoved: dispensersMoved,
        at: at,
        visitId: visitId,
      );
      if (dispensersMoved == 0) return;
      final routeId = await _inventory.todayRouteId(at);
      await _inventory.recordContainerMovement(
        ContainerMovement(
          id: _newId(),
          customerId: rental.customerId,
          containerType: containerType!,
          deliveredQuantity: up ? dispensersMoved : 0,
          returnedQuantity: up ? 0 : dispensersMoved,
          createdAt: at,
          visitId: visitId,
          routeId: routeId,
          rentalQuantityChangeId: changeId,
        ),
      );
    });
  }
}
