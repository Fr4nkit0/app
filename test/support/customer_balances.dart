import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/models/units_in_favor.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';

/// Customer accounts that never load: the sale draft keeps each customer's
/// snapshot balance (`Customer.debtAmount`) and no database is opened.
final unloadedCustomerBalances = customerBalanceProvider.overrideWith(
  (ref, id) => const Stream<int>.empty(),
);

/// Units in favor that never load: the sale draft applies none and no
/// database is opened.
final unloadedUnitsInFavor = customerUnitsInFavorProvider.overrideWith(
  (ref, id) => const Stream<List<UnitsInFavor>>.empty(),
);

/// A customer without an active rental: the visit offers none.
final noActiveRentals = customerActiveRentalsProvider.overrideWith(
  (ref, id) => Stream.value(const <CustomerRental>[]),
);

/// A customer whose rentals lend no container type: no return is locked.
final noLentContainerTypes = customerLentContainerTypesProvider.overrideWith(
  (ref, id) => Stream.value(const <String>{}),
);
