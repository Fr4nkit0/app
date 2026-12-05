import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/inventory/data/repositories/return_locked_inventory.repository.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';
import 'package:app/features/sales/presentation/providers/sale_repository_provider.dart';
import 'package:app/features/visits/presentation/providers/reopen_visit_outcome_provider.dart';

final registerSaleUseCaseProvider = Provider<RegisterSaleUseCase>(
  (ref) => RegisterSaleUseCase(
    saleRepo: ref.watch(saleRepositoryProvider),
    paymentRepo: ref.watch(paymentRepositoryProvider),
    // A sale never takes back the rental's dispenser (S12 b).
    inventoryRepo: ReturnLockedInventoryRepository(
      ref.watch(inventoryRepositoryProvider),
      lockedTypes: ref.watch(lockedReturnTypesProvider),
    ),
    transaction: ref.watch(transactionRunnerProvider),
    // A sale on a stop closed today as Ausente/Sin pedido delivers it.
    reopenVisit: ref.watch(reopenVisitOutcomeProvider),
  ),
);
