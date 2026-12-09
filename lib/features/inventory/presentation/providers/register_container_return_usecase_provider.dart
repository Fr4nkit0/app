import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/inventory/domain/usecases/register_container_return.usecase.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/visits/presentation/providers/reopen_visit_outcome_provider.dart';

final registerContainerReturnUseCaseProvider =
    Provider<RegisterContainerReturnUseCase>(
      (ref) => RegisterContainerReturnUseCase(
        inventoryRepo: ref.watch(inventoryRepositoryProvider),
        transaction: ref.watch(transactionRunnerProvider),
        // The rental's dispenser comes back only with the ending (S12 b).
        lockedTypes: ref.watch(lockedReturnTypesProvider),
        // A return on a stop closed today as Ausente/Sin pedido turns its
        // visit into Entregado (S3).
        reopenVisit: ref.watch(reopenVisitOutcomeProvider),
      ),
    );
