import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/history/domain/models/day_cash.dart';
import 'package:app/features/history/domain/models/day_transfer.dart';
import 'package:app/features/history/presentation/providers/paginated_history_provider.dart';
import 'package:app/features/history/presentation/widgets/history_today_summary_row.dart';

/// S3: the cash close shows "Transferencias cobradas" with the day's
/// transfers total and a detail of each one with its transfer date (or the
/// collection day when it has none); the cash to hand in does not change.
void main() {
  Future<void> pump(
    WidgetTester tester, {
    DayCash cash = const DayCash(collected: 12500, expenses: 6500),
    List<DayTransfer> transfers = const [],
  }) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: HistoryTodaySummaryRow(
          summary: const HistoryTodaySummary(sales: 2),
          cash: cash,
          transfers: transfers,
        ),
      ),
    ),
  );

  final transfers = [
    DayTransfer(
      customerName: 'Ana',
      amount: 9000,
      collectedAt: DateTime(2026, 12, 7, 10),
      transferDate: DateTime(2026, 12, 5),
    ),
    DayTransfer(
      customerName: 'Beto',
      amount: 43000,
      collectedAt: DateTime(2026, 12, 7, 11, 30),
    ),
  ];

  testWidgets('shows the total of the day\'s transfers', (tester) async {
    await pump(tester, transfers: transfers);

    expect(find.text('Transferencias cobradas'), findsOneWidget);
    expect(find.text('\$52.000'), findsOneWidget);
  });

  testWidgets('the cash lines do not change with transfers', (tester) async {
    await pump(tester, transfers: transfers);

    expect(find.text('Efectivo cobrado'), findsOneWidget);
    expect(find.text('\$12.500'), findsOneWidget);
    expect(find.text('Efectivo a rendir'), findsOneWidget);
    expect(find.text('\$6.000'), findsOneWidget);
  });

  testWidgets('with no transfers the line reads \$0', (tester) async {
    await pump(tester);

    expect(find.text('Transferencias cobradas'), findsOneWidget);
    expect(find.text('\$0'), findsOneWidget);
  });

  testWidgets('the detail lists each transfer with its transfer date', (
    tester,
  ) async {
    await pump(tester, transfers: transfers);

    await tester.tap(find.text('Transferencias cobradas'));
    await tester.pumpAndSettle();

    expect(find.text('Ana'), findsOneWidget);
    expect(find.text('\$9.000'), findsOneWidget);
    expect(find.text('Transferido el 05/12'), findsOneWidget);
    expect(find.text('Beto'), findsOneWidget);
    expect(find.text('\$43.000'), findsOneWidget);
    // No transfer date: the day it was collected.
    expect(find.text('Transferido el 07/12'), findsOneWidget);
  });

  testWidgets('no text is smaller than 12, detail included', (tester) async {
    await pump(tester, transfers: transfers);
    await tester.tap(find.text('Transferencias cobradas'));
    await tester.pumpAndSettle();

    for (final text in tester.widgetList<Text>(find.byType(Text))) {
      final size =
          text.style?.fontSize ??
          DefaultTextStyle.of(
            tester.element(find.byWidget(text)),
          ).style.fontSize;
      expect(size, greaterThanOrEqualTo(12), reason: text.data);
    }
  });

  testWidgets('with both flags off the card still shows, without their lines', (
    tester,
  ) async {
    await pump(
      tester,
      cash: const DayCash(collected: 1000, showsExpenses: false),
      transfers: transfers,
    );

    expect(find.text('Efectivo cobrado'), findsOneWidget);
    expect(find.text('Efectivo a rendir'), findsOneWidget);
    expect(find.text('\$1.000'), findsNWidgets(2));
    expect(find.text('Transferencias cobradas'), findsOneWidget);
    expect(find.text('Gastos'), findsNothing);
    expect(find.text('Alquileres adelantados'), findsNothing);
  });
}
