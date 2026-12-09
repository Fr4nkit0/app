import 'package:uuid/uuid.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/payments/domain/transfer_date.dart';
import 'package:app/features/visits/domain/usecases/reopen_visit_outcome.usecase.dart';

String _uuidV4() => const Uuid().v4();

/// A customer pays part or all of their debt, outside of a sale.
class RegisterDebtPaymentUseCase {
  const RegisterDebtPaymentUseCase({
    required PaymentRepository paymentRepo,
    required TransactionRunner transaction,
    DateTime Function() now = DateTime.now,
    String Function() newId = _uuidV4,
    ReopenVisitOutcome? reopenVisit,
  }) : _paymentRepo = paymentRepo,
       _transaction = transaction,
       _now = now,
       _newId = newId,
       _reopenVisit = reopenVisit;

  final PaymentRepository _paymentRepo;
  final TransactionRunner _transaction;
  final DateTime Function() _now;
  final String Function() _newId;

  /// Turns a visit closed today as Ausente or Sin pedido into a delivered
  /// one (S3, #11); null leaves the visit as it is.
  final ReopenVisitOutcome? _reopenVisit;

  /// Records the payments of [split], the customer account and their
  /// pending changes in one unit of work. Throws [ValidationFailure] when
  /// [split] pays nothing or has a negative part, or when the day of its
  /// transfer part ([PaymentSplit.transferDate], S1) is after today or more
  /// than [TransferDate.maxDaysBefore] days before it.
  ///
  /// A payment on a stop whose visit was closed today without a sale
  /// (Ausente, Sin pedido) first turns that visit into a delivered one, in
  /// the same unit of work and queued before the payment
  /// ([ReopenVisitOutcome]).
  Future<void> execute({
    required String customerId,
    required PaymentSplit split,
    String? visitId,
  }) async {
    if (split.cash < 0 || split.transfer < 0 || split.total <= 0) {
      throw const ValidationFailure('Ingresá un monto mayor a 0.');
    }
    final at = _now();
    final transferDate = split.transferDate;
    if (transferDate != null && split.transfer > 0) {
      final problem = TransferDate.problem(transferDate, paidAt: at);
      if (problem != null) throw ValidationFailure(problem);
    }
    final payments = split.toPayments(
      customerId: customerId,
      at: at,
      idFor: (_) => _newId(),
      visitId: visitId,
    );
    await _transaction(() async {
      // The visit edit goes first, so it is pushed before the payment.
      await _reopenVisit?.call(visitId);
      await _paymentRepo.recordPayments(payments);
    });
  }
}
