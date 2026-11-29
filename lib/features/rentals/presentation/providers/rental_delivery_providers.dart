import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/rentals/data/repositories/drift_rental_delivery.repository.dart';
import 'package:app/features/rentals/data/repositories/rental_delivery.repository.dart';
import 'package:app/features/rentals/domain/usecases/cancel_rental_delivery.usecase.dart';
import 'package:app/features/rentals/domain/usecases/register_rental_delivery.usecase.dart';

final rentalDeliveryRepositoryProvider = Provider<RentalDeliveryRepository>(
  (ref) => DriftRentalDeliveryRepository(ref.watch(databaseProvider)),
);

/// Records a delivery fully paid with units in favor (S1).
final registerRentalDeliveryUseCaseProvider =
    Provider<RegisterRentalDeliveryUseCase>(
      (ref) => RegisterRentalDeliveryUseCase(
        repository: ref.watch(rentalDeliveryRepositoryProvider),
        inventory: ref.watch(inventoryRepositoryProvider),
        transaction: ref.watch(transactionRunnerProvider),
      ),
    );

/// Cancels a rental delivery of today (S1).
final cancelRentalDeliveryUseCaseProvider =
    Provider<CancelRentalDeliveryUseCase>(
      (ref) => CancelRentalDeliveryUseCase(
        repository: ref.watch(rentalDeliveryRepositoryProvider),
        inventory: ref.watch(inventoryRepositoryProvider),
        transaction: ref.watch(transactionRunnerProvider),
        now: ref.watch(clockProvider),
      ),
    );
