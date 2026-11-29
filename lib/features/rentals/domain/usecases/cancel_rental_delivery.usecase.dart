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

  /// Cancels a rental delivery of today in one unit of work, the same as a
  /// sale cancellation: its units go back to the customer's units in favor
  /// and to the truck, the containers delivered and returned with it leave
  /// custody, and the cancellation is queued.
  ///
  /// Cancelling a cancelled delivery does nothing. Throws
  /// [ValidationFailure] for a delivery of another day or a too long
  /// reason, and [NotFoundFailure] when the delivery does not exist.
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

      await _repository.cancelDelivery(delivery, at: now, reason: note);
      await _inventory.reverseRentalDeliveryMovements(
        rentalDeliveryId,
        at: now,
      );
    });
  }
}
