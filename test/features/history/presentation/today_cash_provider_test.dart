import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/features/expenses/data/repositories/driver_expense.repository.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';
import 'package:app/features/history/domain/models/day_cash.dart';
import 'package:app/features/history/presentation/providers/today_cash_provider.dart';

/// S2 (#16): "Efectivo a rendir" = cash collected today − today's expenses
/// that are not cancelled; it may go negative.
void main() {
  late AppDatabase db;
  final now = DateTime(2026, 12, 5, 18);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-1'),
            name: 'Ana',
          ),
        );
  });
  tearDown(() => db.close());

  Future<void> pay(
    String id,
    int amount, {
    String method = 'EFECTIVO',
    DateTime? at,
    bool cancelled = false,
  }) => db
      .into(db.paymentTable)
      .insert(
        PaymentTableCompanion.insert(
          paymentId: drift.Value(id),
          customerId: 'c-1',
          amount: amount,
          paymentMethod: method,
          createdAt: drift.Value(at ?? now.subtract(const Duration(hours: 2))),
          status: drift.Value(cancelled ? 'CANCELLED' : 'CONFIRMED'),
          cancelledAt: drift.Value(cancelled ? now : null),
        ),
      );

  Future<void> spend(
    String id,
    int amount, {
    DateTime? at,
    bool cancelled = false,
  }) => DriftDriverExpenseRepository(db).storeFromServer(
    DriverExpense(
      id: id,
      category: ExpenseCategory.cng,
      amount: amount,
      spentAt: at ?? now.subtract(const Duration(hours: 1)),
      origin: ExpenseOrigin.driver,
      status: cancelled
          ? DriverExpenseStatus.cancelled
          : DriverExpenseStatus.confirmed,
      cancelledAt: cancelled ? now : null,
    ),
    serverId: null,
  );

  Future<DayCash?> read({bool enabled = true}) async {
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
        driverExpensesEnabledProvider.overrideWithValue(enabled),
      ],
    );
    addTearDown(container.dispose);
    container.listen(todayCashProvider, (_, _) {});
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    return container.read(todayCashProvider);
  }

  test('counts today\'s cash payments minus today\'s live expenses', () async {
    await pay('cash-1', 10000);
    await pay('cash-2', 2500);
    await pay('transfer', 9000, method: 'TRANSFERENCIA');
    await pay('void', 4000, cancelled: true);
    await pay('yesterday', 7000, at: now.subtract(const Duration(days: 1)));
    await spend('gnc', 5000);
    await spend('lunch', 1500);
    await spend('voided', 800, cancelled: true);
    await spend('old', 300, at: now.subtract(const Duration(days: 1)));

    final cash = await read();

    expect(cash, const DayCash(collected: 12500, expenses: 6500));
    expect(cash!.toHandIn, 6000);
  });

  test('goes negative when the expenses exceed the cash', () async {
    await pay('cash-1', 1000);
    await spend('gnc', 5000);

    final cash = await read();

    expect(cash!.toHandIn, -4000);
  });

  test(
    'with both flags off it is still the cash close, without Gastos',
    () async {
      await pay('cash-1', 1000);
      await spend('gnc', 5000);

      final cash = await read(enabled: false);

      expect(
        cash,
        const DayCash(collected: 1000, expenses: 0, showsExpenses: false),
      );
      expect(cash!.rentalPrepayments, isNull);
      expect(cash.toHandIn, 1000);
    },
  );
}
