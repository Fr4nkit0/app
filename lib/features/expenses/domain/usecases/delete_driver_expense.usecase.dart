import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/expenses/data/repositories/driver_expense.repository.dart';
import 'package:app/features/expenses/domain/driver_expense_rules.dart';

/// The driver removes an expense not pushed yet (S2, #16): the server never
/// heard of it, so it leaves the device with its queued changes.
class DeleteDriverExpenseUseCase {
  const DeleteDriverExpenseUseCase({
    required DriverExpenseRepository repo,
    required TransactionRunner transaction,
  }) : _repo = repo,
       _transaction = transaction;

  final DriverExpenseRepository _repo;
  final TransactionRunner _transaction;

  /// Throws [NotFoundFailure] for an unknown expense and [ValidationFailure]
  /// for one already pushed or the office's.
  Future<void> execute(String id) => _transaction(() async {
    final expense = await _repo.find(id);
    if (expense == null) throw NotFoundFailure('driver expense $id');
    DriverExpenseRules.ensureEditable(expense);
    await _repo.deleteUnsent(id);
  });
}
