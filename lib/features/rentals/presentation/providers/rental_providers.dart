import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/data/repositories/rental.repository.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/models/units_in_favor.dart';
import 'package:app/features/rentals/domain/usecases/end_rental.usecase.dart';

final rentalRepositoryProvider = Provider<RentalRepository>(
  (ref) => DriftRentalRepository(ref.watch(databaseProvider)),
);

/// The active rental subscriptions of a customer.
final customerActiveRentalsProvider =
    StreamProvider.family<List<CustomerRental>, String>(
      (ref, customerId) =>
          ref.watch(rentalRepositoryProvider).watchActiveRentals(customerId),
    );

/// The units in favor of a customer, one per product.
final customerUnitsInFavorProvider =
    StreamProvider.family<List<UnitsInFavor>, String>(
      (ref, customerId) =>
          ref.watch(rentalRepositoryProvider).watchUnitsInFavor(customerId),
    );

final endRentalUseCaseProvider = Provider<EndRentalUseCase>(
  (ref) => EndRentalUseCase(
    ref.watch(rentalRepositoryProvider),
    transaction: ref.watch(transactionRunnerProvider),
    now: ref.watch(clockProvider),
  ),
);
