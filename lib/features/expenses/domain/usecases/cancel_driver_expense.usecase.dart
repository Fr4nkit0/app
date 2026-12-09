import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/expenses/data/repositories/driver_expense.repository.dart';
import 'package:app/features/expenses/domain/driver_expense_rules.dart';

/// The driver cancels an expense the server already holds (S2, #16): it
/// stops counting and the cancellation is queued as a
/// `driver_expense_cancellations` record.
class CancelDriverExpenseUseCase {
  const CancelDriverExpenseUseCase({
    required DriverExpenseRepository repo,
    required TransactionRunner transaction,
    DateTime Function() now = DateTime.now,
  }) : _repo = repo,
       _transaction = transaction,
       _now = now;

  final DriverExpenseRepository _repo;
  final TransactionRunner _transaction;
  final DateTime Function() _now;

  /// Throws [NotFoundFailure] for an unknown expense and [ValidationFailure]
  /// for a reason outside 3..500 characters, an expense not pushed yet,
  /// already cancelled, or the office's.
  Future<void> execute(String id, {required String reason}) =>
      _transaction(() async {
        final expense = await _repo.find(id);
        if (expense == null) throw NotFoundFailure('driver expense $id');
        DriverExpenseRules.ensureCancellable(expense);
        final trimmed = DriverExpenseRules.validateReason(reason);
        await _repo.cancel(id, at: _now(), reason: trimmed);
      });
}
