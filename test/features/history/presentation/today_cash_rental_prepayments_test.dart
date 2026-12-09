import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/history/domain/models/day_cash.dart';
import 'package:app/features/history/presentation/providers/paginated_history_provider.dart';
import 'package:app/features/history/presentation/providers/today_cash_provider.dart';
import 'package:app/features/history/presentation/widgets/history_today_summary_row.dart';

/// S6 (#7, D8): today's cash rental prepayments that are not cancelled are
/// a line "Alquileres adelantados" and count in "Efectivo a rendir" (cash
/// collected + cash prepayments − expenses), only with the flag on.
void main() {
  group('the math', () {
    test('the cash to hand in adds the prepayments', () {
      const cash = DayCash(
        collected: 10000,
        expenses: 3000,
        rentalPrepayments: 86000,
      );
      expect(cash.toHandIn, 93000);
    });

    test('without prepayments (flag off) it is as before', () {
      const cash = DayCash(collected: 10000, expenses: 3000);
      expect(cash.rentalPrepayments, isNull);
      expect(cash.toHandIn, 7000);
    });
  });

  group('the provider', () {
    late AppDatabase db;
    final now = DateTime(2026, 12, 7, 18);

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

    Future<void> prepaid(
      String id,
      int amount, {
      String method = 'CASH',
      DateTime? at,
      bool cancelled = false,
    }) => db
        .into(db.rentalPrepaymentTable)
        .insert(
          RentalPrepaymentTableCompanion.insert(
            prepaymentId: drift.Value(id),
            rentalId: 'r-1',
            customerId: 'c-1',
            periods: 1,
            periodFee: amount,
            amount: amount,
            paymentMethod: method,
            recordedAt: at ?? now.subtract(const Duration(hours: 2)),
            cancelledAt: drift.Value(cancelled ? now : null),
          ),
        );

    Future<void> pay(String id, int amount) => db
        .into(db.paymentTable)
        .insert(
          PaymentTableCompanion.insert(
            paymentId: drift.Value(id),
            customerId: 'c-1',
            amount: amount,
            paymentMethod: 'EFECTIVO',
            createdAt: drift.Value(now.subtract(const Duration(hours: 3))),
          ),
        );

    Future<DayCash?> read({
      bool prepayments = true,
      bool expenses = false,
    }) async {
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          driverExpensesEnabledProvider.overrideWithValue(expenses),
          rentalPrepaymentsEnabledProvider.overrideWithValue(prepayments),
        ],
      );
      addTearDown(container.dispose);
      container.listen(todayCashProvider, (_, _) {});
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      return container.read(todayCashProvider);
    }

    test('counts today\'s live cash prepayments only', () async {
      await pay('cash-1', 10000);
      await prepaid('p-1', 86000);
      await prepaid('p-2', 43000);
      await prepaid('transfer', 43000, method: 'TRANSFER');
      await prepaid('void', 43000, cancelled: true);
      await prepaid(
        'yesterday',
        43000,
        at: now.subtract(const Duration(days: 1)),
      );

      final cash = await read();

      expect(
        cash,
        const DayCash(
          collected: 10000,
          expenses: 0,
          rentalPrepayments: 129000,
          showsExpenses: false,
        ),
      );
      expect(cash!.toHandIn, 139000);
    });

    test('with the expenses flag on too, it subtracts them', () async {
      await pay('cash-1', 10000);
      await prepaid('p-1', 43000);

      final cash = await read(expenses: true);

      expect(cash!.rentalPrepayments, 43000);
      expect(cash.showsExpenses, isTrue);
      expect(cash.toHandIn, 53000);
    });

    test('with the prepayments flag off they are not counted', () async {
      await pay('cash-1', 10000);
      await prepaid('p-1', 43000);

      final cashOnly = await read(prepayments: false);
      expect(cashOnly!.rentalPrepayments, isNull);
      expect(cashOnly.showsExpenses, isFalse);
      expect(cashOnly.toHandIn, 10000);
      final withExpenses = await read(prepayments: false, expenses: true);
      expect(withExpenses!.rentalPrepayments, isNull);
      expect(withExpenses.toHandIn, 10000);
    });
  });

  group('the card', () {
    Future<void> pump(WidgetTester tester, DayCash cash) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: HistoryTodaySummaryRow(
            summary: const HistoryTodaySummary(sales: 1),
            cash: cash,
          ),
        ),
      ),
    );

    testWidgets('shows "Alquileres adelantados" in the cash to hand in', (
      tester,
    ) async {
      await pump(
        tester,
        const DayCash(
          collected: 10000,
          expenses: 3000,
          rentalPrepayments: 86000,
        ),
      );

      expect(find.text('Alquileres adelantados'), findsOneWidget);
      expect(find.text('\$86.000'), findsOneWidget);
      expect(find.text('Gastos'), findsOneWidget);
      expect(find.text('\$93.000'), findsOneWidget);
    });

    testWidgets('only prepayments on: no Gastos line', (tester) async {
      await pump(
        tester,
        const DayCash(
          collected: 10000,
          expenses: 0,
          rentalPrepayments: 43000,
          showsExpenses: false,
        ),
      );

      expect(find.text('Alquileres adelantados'), findsOneWidget);
      expect(find.text('Gastos'), findsNothing);
      expect(find.text('\$53.000'), findsOneWidget);
    });

    testWidgets('without prepayments there is no such line', (tester) async {
      await pump(tester, const DayCash(collected: 10000, expenses: 3000));

      expect(find.text('Alquileres adelantados'), findsNothing);
    });

    testWidgets('no text is smaller than 12', (tester) async {
      await pump(
        tester,
        const DayCash(collected: 10000, expenses: 3000, rentalPrepayments: 1),
      );

      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        final size =
            text.style?.fontSize ??
            DefaultTextStyle.of(
              tester.element(find.byWidget(text)),
            ).style.fontSize;
        expect(size, greaterThanOrEqualTo(12), reason: text.data);
      }
    });
  });
}
