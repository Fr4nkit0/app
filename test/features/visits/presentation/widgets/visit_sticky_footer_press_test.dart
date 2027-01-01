import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/theme/marilin_motion.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/visits/presentation/widgets/visit_sticky_footer.dart';

/// S5: the footer's main action shrinks while pressed, unless it is
/// disabled, and still runs its action on release.
void main() {
  Future<void> pumpFooter(
    WidgetTester tester, {
    required bool hasSoloResult,
    VoidCallback? onPrimaryPressed,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: [MarilinTokens.light]),
      home: Scaffold(
        bottomNavigationBar: VisitStickyFooter(
          isDone: false,
          hasSales: false,
          isSaleSelected: false,
          hasSoloResult: hasSoloResult,
          onBackToRoute: () {},
          onPrimaryPressed: onPrimaryPressed ?? () {},
        ),
      ),
    ),
  );

  double scaleOfPrimary(WidgetTester tester) => tester
      .widget<AnimatedScale>(
        find.ancestor(
          of: find.widgetWithText(FilledButton, 'Cerrar visita'),
          matching: find.byType(AnimatedScale),
        ),
      )
      .scale;

  testWidgets('the enabled main action shrinks while pressed', (tester) async {
    var presses = 0;
    await pumpFooter(
      tester,
      hasSoloResult: true,
      onPrimaryPressed: () {
        presses++;
      },
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Cerrar visita')),
    );
    await tester.pump();
    expect(scaleOfPrimary(tester), MarilinMotion.pressedScale);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(scaleOfPrimary(tester), 1);
    expect(presses, 1);
  });

  testWidgets('the disabled main action does not react', (tester) async {
    await pumpFooter(tester, hasSoloResult: false);

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Cerrar visita')),
    );
    await tester.pump();
    expect(scaleOfPrimary(tester), 1);
    await gesture.up();
  });
}
