import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/expenses/data/repositories/driver_expense.repository.dart';
import 'package:app/features/expenses/domain/driver_expense_rules.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';

/// The driver corrects an expense not pushed yet (S2, #16); its day stays
/// the same.
class EditDriverExpenseUseCase {
  const EditDriverExpenseUseCase({
    required DriverExpenseRepository repo,
    required TransactionRunner transaction,
  }) : _repo = repo,
       _transaction = transaction;

  final DriverExpenseRepository _repo;
  final TransactionRunner _transaction;

  /// Throws [NotFoundFailure] for an unknown expense and [ValidationFailure]
  /// for one already pushed, the office's, or values that break
  /// [DriverExpenseRules.validate].
  Future<DriverExpense> execute({
    required String id,
    required ExpenseCategory category,
    required int amount,
    String? note,
  }) => _transaction(() async {
    final expense = await _repo.find(id);
    if (expense == null) throw NotFoundFailure('driver expense $id');
    DriverExpenseRules.ensureEditable(expense);
    final trimmed = DriverExpenseRules.validate(
      category: category,
      amount: amount,
      note: note,
    );
    final edited = expense.copyWith(
      category: category,
      amount: amount,
      note: () => trimmed,
    );
    await _repo.update(edited);
    return edited;
  });
}
