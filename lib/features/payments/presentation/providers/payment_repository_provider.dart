import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/domain/usecases/cancel_payment.usecase.dart';
import 'package:app/features/payments/domain/usecases/register_debt_payment.usecase.dart';
import 'package:app/features/visits/presentation/providers/reopen_visit_outcome_provider.dart';

final paymentRepositoryProvider = Provider<PaymentRepository>(
  (ref) => DriftPaymentRepository(ref.watch(databaseProvider)),
);

final registerDebtPaymentUseCaseProvider = Provider<RegisterDebtPaymentUseCase>(
  (ref) => RegisterDebtPaymentUseCase(
    paymentRepo: ref.watch(paymentRepositoryProvider),
    transaction: ref.watch(transactionRunnerProvider),
    // A payment on a stop closed today as Ausente/Sin pedido delivers it.
    reopenVisit: ref.watch(reopenVisitOutcomeProvider),
  ),
);

final cancelPaymentUseCaseProvider = Provider<CancelPaymentUseCase>(
  (ref) => CancelPaymentUseCase(
    paymentRepo: ref.watch(paymentRepositoryProvider),
    transaction: ref.watch(transactionRunnerProvider),
    now: ref.watch(clockProvider),
  ),
);

final customerBalanceProvider = StreamProvider.family<int, String>((
  ref,
  customerId,
) {
  return ref.watch(paymentRepositoryProvider).watchCustomerBalance(customerId);
});

/// The payments recorded during the visit to a stop, keyed by its id.
final visitPaymentsProvider = StreamProvider.family<List<Payment>, String>(
  (ref, stopId) =>
      ref.watch(paymentRepositoryProvider).watchVisitPayments(stopId),
);
