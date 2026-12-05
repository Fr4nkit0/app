import 'package:uuid/uuid.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/expenses/data/repositories/driver_expense.repository.dart';
import 'package:app/features/expenses/domain/driver_expense_rules.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';

String _uuidV4() => const Uuid().v4();

/// The driver records money spent during the day (S2, #16): stored with a
/// new uuid, spent now, and queued for push in one unit of work.
class RegisterDriverExpenseUseCase {
  const RegisterDriverExpenseUseCase({
    required DriverExpenseRepository repo,
    required TransactionRunner transaction,
    required bool enabled,
    DateTime Function() now = DateTime.now,
    String Function() newId = _uuidV4,
  }) : _repo = repo,
       _transaction = transaction,
       _enabled = enabled,
       _now = now,
       _newId = newId;

  final DriverExpenseRepository _repo;
  final TransactionRunner _transaction;

  /// The `driverExpensesEnabled` flag: off, nothing is stored or queued.
  final bool _enabled;
  final DateTime Function() _now;
  final String Function() _newId;

  /// Throws [ValidationFailure] with the flag off or when the expense breaks
  /// [DriverExpenseRules.validate].
  Future<DriverExpense> execute({
    required ExpenseCategory category,
    required int amount,
    String? note,
  }) async {
    if (!_enabled) throw const ValidationFailure(DriverExpenseRules.disabled);
    final trimmed = DriverExpenseRules.validate(
      category: category,
      amount: amount,
      note: note,
    );
    final expense = DriverExpense(
      id: _newId(),
      category: category,
      amount: amount,
      note: trimmed,
      spentAt: _now(),
      origin: ExpenseOrigin.driver,
      status: DriverExpenseStatus.pending,
    );
    await _transaction(() => _repo.insert(expense));
    return expense;
  }
}
