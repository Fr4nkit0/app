import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/inventory/domain/usecases/register_container_return.usecase.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';

final registerContainerReturnUseCaseProvider =
    Provider<RegisterContainerReturnUseCase>(
      (ref) => RegisterContainerReturnUseCase(
        inventoryRepo: ref.watch(inventoryRepositoryProvider),
        transaction: ref.watch(transactionRunnerProvider),
        // The rental's dispenser comes back only with the ending (S12 b).
        lockedTypes: ref.watch(lockedReturnTypesProvider),
      ),
    );
