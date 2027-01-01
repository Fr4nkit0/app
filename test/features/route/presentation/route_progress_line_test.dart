import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/marilin_motion.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/widgets/motion/animated_progress_bar.dart';
import 'package:app/features/route/presentation/widgets/route_progress_line.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required int done,
    required int total,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: [MarilinTokens.light]),
      home: Scaffold(
        body: RouteProgressLine(done: done, total: total),
      ),
    ),
  );

  testWidgets('one pending stop is singular', (tester) async {
    await pump(tester, done: 8, total: 9);

    expect(find.text('8 de 9 paradas · 1 pendiente'), findsOneWidget);
  });

  testWidgets('several pending stops are plural', (tester) async {
    await pump(tester, done: 1, total: 3);

    expect(find.text('1 de 3 paradas · 2 pendientes'), findsOneWidget);
  });

  testWidgets('no pending stops are plural', (tester) async {
    await pump(tester, done: 3, total: 3);

    expect(find.text('3 de 3 paradas · 0 pendientes'), findsOneWidget);
  });

  testWidgets('the bar glides to the new progress instead of jumping (S5)', (
    tester,
  ) async {
    double shown() => tester
        .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
        .value!;

    await pump(tester, done: 1, total: 4);
    await tester.pumpAndSettle();
    expect(find.byType(AnimatedProgressBar), findsOneWidget);
    expect(shown(), closeTo(0.25, 1e-9));

    await pump(tester, done: 3, total: 4);
    await tester.pump(MarilinMotion.long ~/ 4);
    expect(shown(), greaterThan(0.25));
    expect(shown(), lessThan(0.75));

    await tester.pumpAndSettle();
    expect(shown(), closeTo(0.75, 1e-9));
  });
}
