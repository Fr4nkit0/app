import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/visits/domain/reschedule_time.dart';
import 'package:app/features/visits/presentation/widgets/visit_reschedule_day_picker.dart';

/// Wednesday 2026-10-28: tomorrow is Thursday and Sunday 2026-11-01 is not
/// an option.
final _now = DateTime(2026, 10, 28, 10);

Future<List<DateTime?>> _pump(
  WidgetTester tester, {
  DateTime? now,
  DateTime? selected,
  RescheduleDayError? error,
  bool allowsToday = true,
}) async {
  final taps = <DateTime?>[];
  final at = now ?? _now;
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: [MarilinTokens.light]),
      home: Scaffold(
        body: VisitRescheduleDayPicker(
          today: at,
          options: rescheduleDays(at),
          selected: selected,
          error: error,
          onSelected: taps.add,
          allowsToday: allowsToday,
        ),
      ),
    ),
  );
  return taps;
}

String _chipLabel(WidgetTester tester, int index) {
  final chip = tester
      .widgetList<ChoiceChip>(find.byType(ChoiceChip))
      .elementAt(index);
  return (chip.label as Text).data!;
}

void main() {
  testWidgets('labels today, tomorrow and the other days with their '
      'weekday and date', (tester) async {
    await _pump(tester);

    final labels = [for (var i = 0; i < 7; i++) _chipLabel(tester, i)];
    expect(labels, [
      'Hoy',
      'Mañana',
      'Vie 30/10',
      'Sáb 31/10',
      'Lun 2/11',
      'Mar 3/11',
      'Mié 4/11',
    ]);
    expect(find.byType(ChoiceChip), findsNWidgets(7));
  });

  testWidgets('a Saturday has no "Mañana": its first option is Monday', (
    tester,
  ) async {
    await _pump(tester, now: DateTime(2026, 10, 31, 10));

    expect(find.text('Mañana'), findsNothing);
    expect(_chipLabel(tester, 1), 'Lun 2/11');
  });

  testWidgets('today is selected by default', (tester) async {
    await _pump(tester);

    final selected = tester
        .widgetList<ChoiceChip>(find.byType(ChoiceChip))
        .where((chip) => chip.selected)
        .map((chip) => (chip.label as Text).data)
        .toList();
    expect(selected, ['Hoy']);
  });

  testWidgets('the selected day is marked', (tester) async {
    await _pump(tester, selected: DateTime(2026, 11, 2));

    final selected = tester
        .widgetList<ChoiceChip>(find.byType(ChoiceChip))
        .where((chip) => chip.selected)
        .map((chip) => (chip.label as Text).data)
        .toList();
    expect(selected, ['Lun 2/11']);
  });

  testWidgets('tapping a day reports it and "Hoy" reports null', (
    tester,
  ) async {
    final taps = await _pump(tester, selected: DateTime(2026, 10, 29));

    await tester.tap(find.text('Vie 30/10'));
    await tester.tap(find.text('Hoy'));

    expect(taps, [DateTime(2026, 10, 30), null]);
  });

  testWidgets('shows the day error under the chips', (tester) async {
    await _pump(tester, error: RescheduleDayError.sunday);

    expect(find.text('Los domingos no hay reparto.'), findsOneWidget);
  });

  testWidgets('shows no error text without an error', (tester) async {
    await _pump(tester);

    expect(find.text('Los domingos no hay reparto.'), findsNothing);
    expect(find.textContaining('Elegí un día'), findsNothing);
  });

  testWidgets('after a container return today is not offered and the '
      'reason is shown (S2)', (tester) async {
    await _pump(tester, selected: DateTime(2026, 10, 29), allowsToday: false);

    expect(find.text('Hoy'), findsNothing);
    expect(_chipLabel(tester, 0), 'Mañana');
    expect(
      find.text('Con devolución de envases, solo se reprograma a otro día.'),
      findsOneWidget,
    );
  });
}
