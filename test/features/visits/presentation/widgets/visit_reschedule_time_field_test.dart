import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/visits/domain/reschedule_time.dart';
import 'package:app/features/visits/presentation/widgets/visit_reschedule_time_field.dart';

Future<void> _pump(
  WidgetTester tester, {
  TimeOfDay? selected,
  DateTime? day,
  RescheduleTimeError? error,
}) => tester.pumpWidget(
  MaterialApp(
    theme: ThemeData(extensions: [MarilinTokens.light]),
    home: Scaffold(
      body: VisitRescheduleTimeField(
        selected: selected,
        day: day,
        error: error,
        onTap: () {},
      ),
    ),
  ),
);

void main() {
  group('today (S4)', () {
    testWidgets('without a time the field says it is optional and shows no '
        'error', (tester) async {
      await _pump(tester);

      expect(find.text('HORA PARA HOY (OPCIONAL)'), findsOneWidget);
      expect(find.text('Sin hora'), findsOneWidget);
      expect(find.text('Elegí una hora posterior a la actual.'), findsNothing);
    });

    testWidgets('a chosen time shows as today', (tester) async {
      await _pump(tester, selected: const TimeOfDay(hour: 16, minute: 5));

      expect(find.text('Hoy, 16:05'), findsOneWidget);
    });

    testWidgets('a past time still shows its error', (tester) async {
      await _pump(
        tester,
        selected: const TimeOfDay(hour: 8, minute: 0),
        error: RescheduleTimeError.notLater,
      );

      expect(
        find.text('Elegí una hora posterior a la actual.'),
        findsOneWidget,
      );
    });
  });

  testWidgets('another day keeps its optional field', (tester) async {
    await _pump(tester, day: DateTime(2026, 10, 30));

    expect(find.text('HORA (OPCIONAL)'), findsOneWidget);
    expect(find.text('Sin hora'), findsOneWidget);
  });
}
