import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/history/domain/models/day_activity.dart';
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
    DaySales? daySales,
    DayVisits? dayVisits,
    List<DayContainerFlow>? dayContainers,
    ThemeData? theme,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.lightTheme,
      home: Scaffold(
        body: HistoryTodaySummaryRow(
          summary: summary,
          cash: cash,
          filter: filter,
          daySales: daySales,
          dayVisits: dayVisits,
          dayContainers: dayContainers,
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

  group('S8: each filter summarizes its own kind', () {
    testWidgets('Ventas shows the count, total, collected and fiado', (
      tester,
    ) async {
      await pump(
        tester,
        summary: busyDay,
        filter: HistoryEntryType.sale,
        daySales: const DaySales(
          count: 5,
          total: 36000,
          collected: 27000,
          owed: 9000,
        ),
      );

      expect(_line('Ventas', '5'), findsOneWidget);
      expect(_line('Total vendido', '\$36.000'), findsOneWidget);
      expect(_line('Cobrado en el momento', '\$27.000'), findsOneWidget);
      expect(_line('Fiado', '\$9.000'), findsOneWidget);
    });

    testWidgets('Visitas shows the visits with and without a sale', (
      tester,
    ) async {
      await pump(
        tester,
        summary: busyDay,
        filter: HistoryEntryType.visit,
        dayVisits: const DayVisits(total: 11, withSale: 4),
      );

      expect(_line('Visitas', '11'), findsOneWidget);
      expect(_line('Con venta', '4'), findsOneWidget);
      expect(_line('Sin venta', '7'), findsOneWidget);
    });

    testWidgets('Entregas shows a row per container type', (tester) async {
      await pump(
        tester,
        summary: busyDay,
        filter: HistoryEntryType.delivery,
        dayContainers: const [
          DayContainerFlow(
            code: 'B20',
            label: 'Bidón 20L',
            delivered: 12,
            returned: 9,
          ),
          DayContainerFlow(code: 'SIFON', label: 'Sifón', returned: 6),
        ],
      );

      expect(find.text('Entregados'), findsOneWidget);
      expect(find.text('Devueltos'), findsOneWidget);
      expect(_row('Bidón 20L', ['12', '9']), findsOneWidget);
      expect(_row('Sifón', ['0', '6']), findsOneWidget);
    });

    testWidgets('Entregas without movements says so', (tester) async {
      await pump(
        tester,
        summary: busyDay,
        filter: HistoryEntryType.delivery,
        dayContainers: const [],
      );

      expect(find.text('Sin movimientos de envases hoy.'), findsOneWidget);
      expect(find.text('Entregados'), findsNothing);
    });

    testWidgets('no card shows while its summary is not given', (tester) async {
      for (final filter in [
        HistoryEntryType.sale,
        HistoryEntryType.visit,
        HistoryEntryType.delivery,
      ]) {
        await pump(tester, summary: busyDay, filter: filter);

        for (final label in [
          'Total vendido',
          'Con venta',
          'Entregados',
          'Sin movimientos de envases hoy.',
        ]) {
          expect(find.text(label), findsNothing);
        }
      }
    });

    testWidgets('the cards read in dark mode with no text under 12', (
      tester,
    ) async {
      final dark = AppTheme.darkTheme;
      for (final (filter, sales, visits, containers) in [
        (
          HistoryEntryType.sale,
          const DaySales(count: 1, total: 100, collected: 100),
          null,
          null,
        ),
        (
          HistoryEntryType.visit,
          null,
          const DayVisits(total: 2, withSale: 1),
          null,
        ),
        (
          HistoryEntryType.delivery,
          null,
          null,
          const [DayContainerFlow(code: 'B20', label: 'Bidón', delivered: 1)],
        ),
      ]) {
        await pump(
          tester,
          summary: busyDay,
          filter: filter,
          daySales: sales,
          dayVisits: visits,
          dayContainers: containers,
          theme: dark,
        );

        final surface = dark.scaffoldBackgroundColor;
        for (final text in tester.widgetList<Text>(find.byType(Text))) {
          final style = DefaultTextStyle.of(
            tester.element(find.byWidget(text)),
          ).style.merge(text.style);
          expect(style.fontSize, greaterThanOrEqualTo(12), reason: text.data);
          expect(style.color, isNot(surface), reason: text.data);
        }
      }
    });
  });
}

/// A label/value line of a summary card.
Finder _line(String label, String value) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate(
    (w) =>
        w is Row &&
        w.children.length == 2 &&
        w.children.last is Text &&
        (w.children.last as Text).data == value,
  ),
);

/// A row of the containers card: the type's label then its values.
Finder _row(String label, List<String> values) => find.byWidgetPredicate((w) {
  if (w is! Row) return false;
  final texts = [
    for (final child in w.children)
      ...switch (child) {
        Text(:final data) => [data],
        Expanded(child: Text(:final data)) => [data],
        SizedBox(child: Text(:final data)) => [data],
        _ => const <String?>[],
      },
  ];
  return texts.length == values.length + 1 &&
      texts.first == label &&
      [for (final v in texts.skip(1)) v].join('|') == values.join('|');
});
