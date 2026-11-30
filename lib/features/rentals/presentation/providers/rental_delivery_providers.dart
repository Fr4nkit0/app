import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/inventory/data/repositories/return_locked_inventory.repository.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/rentals/data/repositories/drift_rental_delivery.repository.dart';
import 'package:app/features/rentals/data/repositories/rental_delivery.repository.dart';
import 'package:app/features/rentals/domain/models/rental_delivery.dart';
import 'package:app/features/rentals/domain/usecases/cancel_rental_delivery.usecase.dart';
import 'package:app/features/rentals/domain/usecases/register_rental_delivery.usecase.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';

final rentalDeliveryRepositoryProvider = Provider<RentalDeliveryRepository>(
  (ref) => DriftRentalDeliveryRepository(ref.watch(databaseProvider)),
);

/// Records a delivery fully paid with units in favor (S1). Like a sale, it
/// never takes back the rental's dispenser (S12 b).
final registerRentalDeliveryUseCaseProvider =
    Provider<RegisterRentalDeliveryUseCase>(
      (ref) => RegisterRentalDeliveryUseCase(
        repository: ref.watch(rentalDeliveryRepositoryProvider),
        inventory: ReturnLockedInventoryRepository(
          ref.watch(inventoryRepositoryProvider),
          lockedTypes: ref.watch(lockedReturnTypesProvider),
        ),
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

/// The rental deliveries of a visit, keyed by its stop's id, for its record
/// (S8). With RENTAL_DELIVERIES off there are none, so the database is not
/// read.
final visitRentalDeliveriesProvider =
    StreamProvider.family<List<RentalDeliveryRecord>, String>((ref, visitId) {
      if (!ref.watch(rentalDeliveriesEnabledProvider)) {
        return Stream.value(const []);
      }
      return ref
          .watch(rentalDeliveryRepositoryProvider)
          .watchVisitDeliveries(visitId);
    });
