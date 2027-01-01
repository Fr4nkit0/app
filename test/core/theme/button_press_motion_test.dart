import 'package:app/core/theme/app.theme.dart';
import 'package:app/core/theme/button_press_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget button, {bool reduceMotion = false}) => MaterialApp(
  theme: AppTheme.lightTheme,
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduceMotion),
    child: Scaffold(
      body: Center(child: SizedBox(width: 240, child: button)),
    ),
  ),
);

double _contentScale(WidgetTester tester) => tester
    .widget<Transform>(
      find.descendant(
        of: find.byType(ButtonPressContent),
        matching: find.byType(Transform),
      ),
    )
    .transform
    .entry(0, 0); // x scale; Transform.scale keeps z at 1

BorderRadiusGeometry _radius(WidgetTester tester, Finder button) =>
    (tester
                .widget<Material>(
                  find.descendant(of: button, matching: find.byType(Material)),
                )
                .shape!
            as RoundedRectangleBorder)
        .borderRadius;

void main() {
  final buttons = <String, Widget Function(VoidCallback?)>{
    'FilledButton': (onPressed) =>
        FilledButton(onPressed: onPressed, child: const Text('ok')),
    'ElevatedButton': (onPressed) =>
        ElevatedButton(onPressed: onPressed, child: const Text('ok')),
    'OutlinedButton': (onPressed) =>
        OutlinedButton(onPressed: onPressed, child: const Text('ok')),
    'TextButton': (onPressed) =>
        TextButton(onPressed: onPressed, child: const Text('ok')),
    'IconButton': (onPressed) =>
        IconButton(onPressed: onPressed, icon: const Icon(Icons.add)),
  };

  for (final MapEntry(key: name, value: build) in buttons.entries) {
    testWidgets('$name content squeezes while pressed and springs back', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(_app(build(() => taps++)));
      expect(_contentScale(tester), 1);

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(ButtonPressContent)),
      );
      await tester.pumpAndSettle();
      expect(
        _contentScale(tester),
        closeTo(ButtonPressMotion.contentScale, 1e-6),
      );

      await gesture.up();
      await tester.pumpAndSettle();
      expect(_contentScale(tester), 1);
      expect(taps, 1, reason: 'the press effect never eats the tap');
    });
  }

  for (final name in ['FilledButton', 'ElevatedButton', 'OutlinedButton']) {
    testWidgets('$name morphs its corners while pressed', (tester) async {
      await tester.pumpWidget(_app(buttons[name]!(() {})));
      final button = find.byType(ButtonPressContent);
      final finder = find.ancestor(
        of: button,
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      );
      expect(
        _radius(tester, finder),
        BorderRadius.circular(ButtonPressMotion.restRadius),
      );

      final gesture = await tester.startGesture(tester.getCenter(button));
      await tester.pumpAndSettle();
      expect(
        _radius(tester, finder),
        BorderRadius.circular(ButtonPressMotion.pressedRadius),
      );

      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        _radius(tester, finder),
        BorderRadius.circular(ButtonPressMotion.restRadius),
      );
    });
  }

  testWidgets('a disabled button does not react to a press', (tester) async {
    await tester.pumpWidget(_app(buttons['FilledButton']!(null)));
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(ButtonPressContent)),
    );
    await tester.pumpAndSettle();
    expect(_contentScale(tester), 1);
    await gesture.up();
  });

  testWidgets('the content stays still under reduced motion', (tester) async {
    await tester.pumpWidget(
      _app(buttons['FilledButton']!(() {}), reduceMotion: true),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(ButtonPressContent)),
    );
    await tester.pumpAndSettle();
    expect(_contentScale(tester), 1);
    await gesture.up();
  });
}
