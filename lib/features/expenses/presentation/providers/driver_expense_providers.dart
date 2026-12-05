import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/expenses/data/repositories/driver_expense.repository.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';
import 'package:app/features/expenses/domain/usecases/cancel_driver_expense.usecase.dart';
import 'package:app/features/expenses/domain/usecases/delete_driver_expense.usecase.dart';
import 'package:app/features/expenses/domain/usecases/edit_driver_expense.usecase.dart';
import 'package:app/features/expenses/domain/usecases/register_driver_expense.usecase.dart';

/// Where the driver's expenses are stored and queued (S2, #16).
final driverExpenseRepositoryProvider = Provider<DriverExpenseRepository>(
  (ref) => DriftDriverExpenseRepository(ref.watch(databaseProvider)),
);

/// Today's expenses, oldest first, following every change.
final todayDriverExpensesProvider =
    StreamProvider.autoDispose<List<DriverExpense>>(
      (ref) => ref
          .watch(driverExpenseRepositoryProvider)
          .watchDay(ref.watch(clockProvider)()),
    );

final registerDriverExpenseUseCaseProvider =
    Provider<RegisterDriverExpenseUseCase>(
      (ref) => RegisterDriverExpenseUseCase(
        repo: ref.watch(driverExpenseRepositoryProvider),
        transaction: ref.watch(transactionRunnerProvider),
        enabled: ref.watch(driverExpensesEnabledProvider),
        now: ref.watch(clockProvider),
      ),
    );

final editDriverExpenseUseCaseProvider = Provider<EditDriverExpenseUseCase>(
  (ref) => EditDriverExpenseUseCase(
    repo: ref.watch(driverExpenseRepositoryProvider),
    transaction: ref.watch(transactionRunnerProvider),
  ),
);

final deleteDriverExpenseUseCaseProvider = Provider<DeleteDriverExpenseUseCase>(
  (ref) => DeleteDriverExpenseUseCase(
    repo: ref.watch(driverExpenseRepositoryProvider),
    transaction: ref.watch(transactionRunnerProvider),
  ),
);

final cancelDriverExpenseUseCaseProvider = Provider<CancelDriverExpenseUseCase>(
  (ref) => CancelDriverExpenseUseCase(
    repo: ref.watch(driverExpenseRepositoryProvider),
    transaction: ref.watch(transactionRunnerProvider),
    now: ref.watch(clockProvider),
  ),
);
