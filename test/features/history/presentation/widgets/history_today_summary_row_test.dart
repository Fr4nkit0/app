import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/history/domain/models/day_cash.dart';
import 'package:app/features/history/domain/models/history_entry_type.dart';
import 'package:app/features/history/presentation/providers/paginated_history_provider.dart';
import 'package:app/features/history/presentation/widgets/history_today_summary_row.dart';

/// S2 (#16): the day summary shows the cash collected, the expenses and the
/// cash to hand in, only when it is given one (the flag is on).
void main() {
  Future<void> pump(
    WidgetTester tester, {
    HistoryTodaySummary summary = const HistoryTodaySummary(sales: 2),
    DayCash? cash,
    HistoryEntryType? filter,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: HistoryTodaySummaryRow(
          summary: summary,
          cash: cash,
          filter: filter,
        ),
      ),
    ),
  );

  testWidgets('shows Gastos and Efectivo a rendir with the cash', (
    tester,
  ) async {
    await pump(tester, cash: const DayCash(collected: 12500, expenses: 6500));

    expect(find.text('Efectivo cobrado'), findsOneWidget);
    expect(find.text('\$12.500'), findsOneWidget);
    expect(find.text('Gastos'), findsOneWidget);
    expect(find.text('-\$6.500'), findsOneWidget);
    expect(find.text('Efectivo a rendir'), findsOneWidget);
    expect(find.text('\$6.000'), findsOneWidget);
  });

  testWidgets('a negative cash to hand in reads with its sign', (tester) async {
    await pump(tester, cash: const DayCash(collected: 1000, expenses: 5000));

    expect(find.text('Efectivo a rendir'), findsOneWidget);
    expect(find.text('-\$4.000'), findsOneWidget);
  });

  testWidgets('the cash shows even before any activity', (tester) async {
    await pump(
      tester,
      summary: const HistoryTodaySummary(),
      cash: const DayCash(collected: 0, expenses: 300),
    );

    expect(find.text('Todavía no hay actividad registrada hoy.'), findsOne);
    expect(find.text('Efectivo a rendir'), findsOneWidget);
    expect(find.text('-\$300'), findsNWidgets(2));
  });

  testWidgets('without cash (flag off) it is the counts as before', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('Ventas'), findsOneWidget);
    expect(find.text('Gastos'), findsNothing);
    expect(find.text('Efectivo a rendir'), findsNothing);
  });

  testWidgets('no text is smaller than 12', (tester) async {
    await pump(tester, cash: const DayCash(collected: 12500, expenses: 6500));

    for (final text in tester.widgetList<Text>(find.byType(Text))) {
      final size =
          text.style?.fontSize ??
          DefaultTextStyle.of(
            tester.element(find.byWidget(text)),
          ).style.fontSize;
      expect(size, greaterThanOrEqualTo(12), reason: text.data);
    }
  });

  const busyDay = HistoryTodaySummary(
    sales: 5,
    visits: 11,
    payments: 7,
    deliveries: 4,
  );

  testWidgets('without a filter it counts sales, visits and payments', (
    tester,
  ) async {
    await pump(tester, summary: busyDay);

    for (final label in ['Ventas', 'Visitas', 'Cobros']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('Entregas'), findsNothing);
  });

  for (final (filter, label, count) in [
    (HistoryEntryType.sale, 'Ventas', '5'),
    (HistoryEntryType.visit, 'Visitas', '11'),
    (HistoryEntryType.payment, 'Cobros', '7'),
    (HistoryEntryType.delivery, 'Entregas', '4'),
  ]) {
    testWidgets('the $label filter counts only its own kind', (tester) async {
      await pump(tester, summary: busyDay, filter: filter);

      expect(find.text(label), findsOneWidget);
      expect(find.text(count), findsOneWidget);
      for (final other in ['Ventas', 'Visitas', 'Cobros', 'Entregas']) {
        if (other != label) expect(find.text(other), findsNothing);
      }
    });
  }
}
