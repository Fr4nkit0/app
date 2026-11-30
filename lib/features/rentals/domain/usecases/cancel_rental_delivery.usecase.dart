import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/rentals/data/repositories/rental_delivery.repository.dart';
import 'package:app/features/sales/domain/cancellation_reason.dart';
import 'package:app/features/sales/domain/same_day.dart';

class CancelRentalDeliveryUseCase {
  CancelRentalDeliveryUseCase({
    required RentalDeliveryRepository repository,
    required InventoryRepository inventory,
    required TransactionRunner transaction,
    DateTime Function() now = DateTime.now,
  }) : _repository = repository,
       _inventory = inventory,
       _transaction = transaction,
       _now = now;

  final RentalDeliveryRepository _repository;
  final InventoryRepository _inventory;
  final TransactionRunner _transaction;
  final DateTime Function() _now;

  static const rejectedByServer =
      'La entrega fue rechazada por el servidor: no se puede anular.';

  /// Cancels a rental delivery of today in one unit of work, the same as a
  /// sale cancellation: its units go back to the customer's units in favor
  /// and to the truck, the containers delivered and returned with it leave
  /// custody, and the cancellation is queued.
  ///
  /// Cancelling a cancelled delivery does nothing. Throws
  /// [ValidationFailure] for a delivery of another day, one the server
  /// rejected (its units were already given back, so nothing is queued) or
  /// a too long reason, and [NotFoundFailure] when the delivery does not
  /// exist.
  Future<void> execute(String rentalDeliveryId, {String? reason}) async {
    final note = cancellationReason(reason);
    final now = _now();
    await _transaction(() async {
      final delivery = await _repository.findDelivery(rentalDeliveryId);
      if (delivery == null) throw const NotFoundFailure('rental delivery');
      if (delivery.isCancelled) return;
      if (!isSameDay(delivery.date, now)) {
        throw const ValidationFailure(
          'Solo se pueden anular las entregas de hoy.',
        );
      }
      if (await _repository.isRejected(rentalDeliveryId)) {
        throw const ValidationFailure(rejectedByServer);
      }

      await _repository.cancelDelivery(delivery, at: now, reason: note);
      await _inventory.reverseRentalDeliveryMovements(
        rentalDeliveryId,
        at: now,
      );
    });
  }

  /// Applies a cancellation the server already holds (the office or a
  /// previous push cancelled [rentalDeliveryId] at [at]) with the same
  /// effects as [execute], whatever its day, and queues nothing.
  ///
  /// Returns false, changing nothing, when the delivery is not on the
  /// device or is already cancelled.
  Future<bool> applyServerCancellation(
    String rentalDeliveryId, {
    required DateTime at,
    String? reason,
  }) => _transaction(() async {
    final delivery = await _repository.findDelivery(rentalDeliveryId);
    if (delivery == null || delivery.isCancelled) return false;
    await _repository.cancelDelivery(
      delivery,
      at: at,
      reason: reason,
      queue: false,
    );
    await _inventory.reverseRentalDeliveryMovements(rentalDeliveryId, at: at);
    return true;
  });
}
