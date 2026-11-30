import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/rentals/data/repositories/rental_delivery.repository.dart';
import 'package:app/features/rentals/domain/models/rental_delivery.dart';

class RegisterRentalDeliveryUseCase {
  const RegisterRentalDeliveryUseCase({
    required RentalDeliveryRepository repository,
    required InventoryRepository inventory,
    required TransactionRunner transaction,
  }) : _repository = repository,
       _inventory = inventory,
       _transaction = transaction;

  final RentalDeliveryRepository _repository;
  final InventoryRepository _inventory;
  final TransactionRunner _transaction;

  /// Records [delivery] and its [containerMovements] (linked to it) in one
  /// unit of work: no sale, no payment and no account entry (S1). It takes
  /// the units from the customer's units in favor and from the truck stock.
  ///
  /// Like the server (S5), more units than the customer holds are not
  /// refused: their units in favor go below zero. Throws [ValidationFailure]
  /// for a delivery without lines, a line below 1 unit or a product listed
  /// twice, which the server rejects.
  Future<void> execute(
    RentalDelivery delivery, {
    List<ContainerMovement>? containerMovements,
  }) async {
    if (delivery.lines.isEmpty) {
      throw const ValidationFailure('La entrega no tiene productos.');
    }
    if (delivery.lines.any((l) => l.quantity < 1)) {
      throw const ValidationFailure(
        'Cada producto de la entrega lleva al menos 1 unidad.',
      );
    }
    final products = {for (final l in delivery.lines) l.productId};
    if (products.length != delivery.lines.length) {
      throw const ValidationFailure('La entrega repite un producto.');
    }

    await _transaction(() async {
      await _repository.saveDelivery(delivery);
      for (final movement in containerMovements ?? const []) {
        await _inventory.recordContainerMovement(
          movement.withRentalDelivery(delivery.id),
        );
      }
    });
  }
}
