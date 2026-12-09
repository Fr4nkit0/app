import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';
import 'package:app/features/expenses/presentation/providers/driver_expense_providers.dart';
import 'package:app/features/history/data/repositories/day_cash.repository.dart';
import 'package:app/features/history/domain/models/day_cash.dart';
import 'package:app/features/history/domain/models/day_transfer.dart';

final dayCashRepositoryProvider = Provider<DayCashRepository>(
  (ref) => DayCashRepository(ref.watch(databaseProvider)),
);

/// Today's cash payments that are not cancelled, in whole pesos.
final cashCollectedTodayProvider = StreamProvider.autoDispose<int>(
  (ref) => ref
      .watch(dayCashRepositoryProvider)
      .watchCashCollected(ref.watch(clockProvider)()),
);

/// Today's cash rental prepayments that are not cancelled, in whole pesos
/// (S6, #7).
final cashRentalPrepaymentsTodayProvider = StreamProvider.autoDispose<int>(
  (ref) => ref
      .watch(dayCashRepositoryProvider)
      .watchCashRentalPrepayments(ref.watch(clockProvider)()),
);

/// Today's transfer payments and rental prepayments paid by transfer that
/// are not cancelled (S3), shown in the cash close apart from the cash.
final todayTransfersProvider = StreamProvider.autoDispose<List<DayTransfer>>(
  (ref) => ref
      .watch(dayCashRepositoryProvider)
      .watchTransfers(ref.watch(clockProvider)()),
);

/// The day's cash to hand in (S2, #16; S6, #7; S3): always, so the day's
/// transfers show with it; the driver expenses and the rental prepayments
/// flags each add only their own part. Null until every part it needs was
/// read.
final todayCashProvider = Provider.autoDispose<DayCash?>((ref) {
  final expensesOn = ref.watch(driverExpensesEnabledProvider);
  final prepaymentsOn = ref.watch(rentalPrepaymentsEnabledProvider);
  final collected = ref.watch(cashCollectedTodayProvider).value;
  if (collected == null) return null;
  var expenses = 0;
  if (expensesOn) {
    final spent = ref.watch(todayDriverExpensesProvider).value;
    if (spent == null) return null;
    expenses = countedExpensesTotal(spent);
  }
  int? prepaid;
  if (prepaymentsOn) {
    prepaid = ref.watch(cashRentalPrepaymentsTodayProvider).value;
    if (prepaid == null) return null;
  }
  return DayCash(
    collected: collected,
    expenses: expenses,
    rentalPrepayments: prepaid,
    showsExpenses: expensesOn,
  );
});
