import 'package:uuid/uuid.dart';

import 'package:app/core/errors/domain_failure.dart';

import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/inventory/domain/return_locks.dart';
import 'package:app/features/visits/domain/usecases/reopen_visit_outcome.usecase.dart';

String _uuidV4() => const Uuid().v4();

/// Containers a customer hands back without a sale.
class RegisterContainerReturnUseCase {
  const RegisterContainerReturnUseCase({
    required InventoryRepository inventoryRepo,
    required TransactionRunner transaction,
    DateTime Function() now = DateTime.now,
    String Function() newId = _uuidV4,
    LockedReturnTypes lockedTypes = noLockedReturnTypes,
    ReopenVisitOutcome? reopenVisit,
  }) : _inventoryRepo = inventoryRepo,
       _transaction = transaction,
       _now = now,
       _newId = newId,
       _lockedTypes = lockedTypes,
       _reopenVisit = reopenVisit;

  final InventoryRepository _inventoryRepo;
  final TransactionRunner _transaction;
  final DateTime Function() _now;
  final String Function() _newId;
  final LockedReturnTypes _lockedTypes;

  /// Turns a visit closed today as Ausente or Sin pedido into a delivered
  /// one (S3, #11); null leaves the visit as it is.
  final ReopenVisitOutcome? _reopenVisit;

  /// Records one movement per container code in [returns] with a returned
  /// quantity above zero, all of them or none; all zeros record nothing.
  /// Throws [ValidationFailure] ([lockedReturnMessage]) and records nothing
  /// when one of them is a type the customer's active rental lends (S12 b).
  ///
  /// A return on a stop whose visit was closed today without a sale
  /// (Ausente, Sin pedido) first turns that visit into a delivered one, in
  /// the same unit of work and queued before the movements
  /// ([ReopenVisitOutcome]).
  Future<void> execute({
    required String customerId,
    required Map<String, int> returns,
    String? visitId,
    String? routeId,
  }) async {
    final returned = {
      for (final entry in returns.entries)
        if (entry.value > 0) entry.key: entry.value,
    };
    if (returned.isEmpty) return;

    final at = _now();
    final movements = [
      for (final entry in returned.entries)
        ContainerMovement(
          id: _newId(),
          customerId: customerId,
          containerType: entry.key,
          deliveredQuantity: 0,
          returnedQuantity: entry.value,
          createdAt: at,
          visitId: visitId,
          routeId: routeId,
        ),
    ];
    await ensureNoLockedReturns(movements, _lockedTypes);
    await _transaction(() async {
      // The visit edit goes first, so it is pushed before the movements.
      await _reopenVisit?.call(visitId);
      for (final movement in movements) {
        await _inventoryRepo.recordContainerMovement(movement);
      }
    });
  }
}
