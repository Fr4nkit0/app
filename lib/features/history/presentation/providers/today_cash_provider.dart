import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';
import 'package:app/features/expenses/presentation/providers/driver_expense_providers.dart';
import 'package:app/features/history/data/repositories/day_cash.repository.dart';
import 'package:app/features/history/domain/models/day_cash.dart';

final dayCashRepositoryProvider = Provider<DayCashRepository>(
  (ref) => DayCashRepository(ref.watch(databaseProvider)),
);

/// Today's cash payments that are not cancelled, in whole pesos.
final cashCollectedTodayProvider = StreamProvider.autoDispose<int>(
  (ref) => ref
      .watch(dayCashRepositoryProvider)
      .watchCashCollected(ref.watch(clockProvider)()),
);

/// The day's cash to hand in (S2, #16): only with the driver expenses flag
/// on, and null until both the payments and the expenses were read.
final todayCashProvider = Provider.autoDispose<DayCash?>((ref) {
  if (!ref.watch(driverExpensesEnabledProvider)) return null;
  final collected = ref.watch(cashCollectedTodayProvider).value;
  final expenses = ref.watch(todayDriverExpensesProvider).value;
  if (collected == null || expenses == null) return null;
  return DayCash(
    collected: collected,
    expenses: countedExpensesTotal(expenses),
  );
});
