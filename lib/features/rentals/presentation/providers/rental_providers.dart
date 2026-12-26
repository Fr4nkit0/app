import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/inventory/domain/return_locks.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/data/repositories/rental.repository.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/models/units_in_favor.dart';
import 'package:app/features/rentals/domain/rental_fee.dart';
import 'package:app/features/products/data/repositories/drift.product.repository.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/domain/usecases/change_rental_quantity.usecase.dart';
import 'package:app/features/rentals/domain/usecases/end_rental.usecase.dart';
import 'package:app/features/rentals/domain/usecases/schedule_rental.usecase.dart';
import 'package:app/features/rentals/domain/usecases/start_rental.usecase.dart';
import 'package:app/features/rentals/presentation/providers/rental_delivery_providers.dart';
import 'package:app/features/sales/presentation/providers/register_sale_usecase_provider.dart';

final rentalRepositoryProvider = Provider<RentalRepository>(
  (ref) => DriftRentalRepository(ref.watch(databaseProvider)),
);

/// Prices a rental's fee as the server does (field test 7, S3).
final rentalFeeResolverProvider = Provider<RentalFeeResolver>(
  (ref) => RentalFeeResolver(
    products: ref.watch(driftProductRepositoryProvider),
    now: ref.watch(clockProvider),
  ),
);

/// The active rental subscriptions of a customer, each with its current fee
/// ([RentalFeeResolver]): creating, editing or deleting an agreement of the
/// rental product updates it at once (field test 7, S3).
final customerActiveRentalsProvider =
    StreamProvider.family<List<CustomerRental>, String>((ref, customerId) {
      final fees = ref.watch(rentalFeeResolverProvider);
      return ref
          .watch(rentalRepositoryProvider)
          .watchActiveRentals(customerId)
          .asyncMap(fees.currentAll);
    });

/// The units in favor of a customer, one per product.
final customerUnitsInFavorProvider =
    StreamProvider.family<List<UnitsInFavor>, String>(
      (ref, customerId) =>
          ref.watch(rentalRepositoryProvider).watchUnitsInFavor(customerId),
    );

/// The products the active rentals of a customer include (the bidones): a
/// sale takes every unit of them on the rental (S6 D5).
final customerRentalIncludedProductsProvider =
    StreamProvider.family<Set<String>, String>(
      (ref, customerId) =>
          ref.watch(rentalRepositoryProvider).watchIncludedProducts(customerId),
    );

/// Every customer with an active rental and the units in favor they hold,
/// for the route stop cards: one query for the whole route.
final activeRentalUnitsProvider = StreamProvider<Map<String, int>>(
  (ref) => ref.watch(rentalRepositoryProvider).watchActiveRentalUnits(),
);

/// The container types the active rentals of a customer lend (the
/// dispenser): a return dialog shows them locked (S12 b).
final customerLentContainerTypesProvider =
    StreamProvider.family<Set<String>, String>((ref, customerId) {
      return ref
          .watch(rentalRepositoryProvider)
          .watchLentContainerTypes(customerId);
    });

/// Reads the types a customer cannot hand back with a loose return; the
/// use cases of those returns refuse them (S12 b).
final lockedReturnTypesProvider = Provider<LockedReturnTypes>((ref) {
  return ref.watch(rentalRepositoryProvider).lentContainerTypes;
});

final endRentalUseCaseProvider = Provider<EndRentalUseCase>(
  (ref) => EndRentalUseCase(
    ref.watch(rentalRepositoryProvider),
    inventory: ref.watch(inventoryRepositoryProvider),
    // The dispenser return travels with the ending, with the same server
    // deploy as rental deliveries (S13).
    carryDispenser: ref.watch(rentalDeliveriesEnabledProvider),
    transaction: ref.watch(transactionRunnerProvider),
    now: ref.watch(clockProvider),
  ),
);

/// Changes how many dispensers a rental covers (S14, S15); only with the
/// server deploy of rental deliveries.
final changeRentalQuantityUseCaseProvider =
    Provider<ChangeRentalQuantityUseCase>(
      (ref) => ChangeRentalQuantityUseCase(
        ref.watch(rentalRepositoryProvider),
        inventory: ref.watch(inventoryRepositoryProvider),
        enabled: ref.watch(rentalDeliveriesEnabledProvider),
        transaction: ref.watch(transactionRunnerProvider),
        now: ref.watch(clockProvider),
      ),
    );

/// The rental products the driver can start (S17 a).
final rentalOffersProvider = StreamProvider<List<RentalOffer>>(
  (ref) => ref.watch(rentalRepositoryProvider).watchRentalOffers(),
);

final startRentalUseCaseProvider = Provider<StartRentalUseCase>(
  (ref) => StartRentalUseCase(
    ref.watch(rentalRepositoryProvider),
    inventory: ref.watch(inventoryRepositoryProvider),
    products: ref.watch(driftProductRepositoryProvider),
    registerSale: ref.watch(registerSaleUseCaseProvider),
    registerPayment: ref.watch(registerDebtPaymentUseCaseProvider),
    // The bidones left with the start are a rental delivery, not a $0
    // sale, only with rental deliveries on (S1).
    registerDelivery: ref.watch(rentalDeliveriesEnabledProvider)
        ? ref.watch(registerRentalDeliveryUseCaseProvider)
        : null,
    // The dispenser travels with the start, with the same server deploy
    // (S13).
    carryDispenser: ref.watch(rentalDeliveriesEnabledProvider),
    transaction: ref.watch(transactionRunnerProvider),
    now: ref.watch(clockProvider),
  ),
);

/// The first fee of a rental product for a customer today (S9): the
/// agreement in force, else the list price; null when it cannot be
/// resolved.
final rentalFirstFeeProvider = FutureProvider.autoDispose
    .family<int?, ({String customerId, String productId})>(
      (ref, key) => ref
          .watch(startRentalUseCaseProvider)
          .firstFee(key.customerId, key.productId),
    );

final scheduleRentalUseCaseProvider = Provider<ScheduleRentalUseCase>(
  (ref) => ScheduleRentalUseCase(
    ref.watch(rentalRepositoryProvider),
    transaction: ref.watch(transactionRunnerProvider),
    now: ref.watch(clockProvider),
  ),
);
