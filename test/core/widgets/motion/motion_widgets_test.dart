import 'package:app/core/theme/marilin_motion.dart';
import 'package:app/core/widgets/motion/animated_progress_bar.dart';
import 'package:app/core/widgets/motion/appear.dart';
import 'package:app/core/widgets/motion/loading_skeleton.dart';
import 'package:app/core/widgets/motion/pressable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skeletonizer/skeletonizer.dart';

Widget _app(Widget child, {bool reduceMotion = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduceMotion),
    child: Scaffold(body: Center(child: child)),
  ),
);

/// Skeletonizer's factory builds a private subtype.
final _skeletonizer = find.byWidgetPredicate((w) => w is Skeletonizer);

double _opacityOf(WidgetTester tester, Finder appear) => tester
    .widget<FadeTransition>(
      find.descendant(of: appear, matching: find.byType(FadeTransition)),
    )
    .opacity
    .value;

void main() {
  group('MarilinMotion', () {
    testWidgets('keeps durations when motion is allowed', (tester) async {
      late Duration resolved;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              resolved = MarilinMotion.resolve(context, MarilinMotion.medium);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(resolved, MarilinMotion.medium);
    });

    testWidgets('collapses durations to zero under reduced motion', (
      tester,
    ) async {
      late Duration resolved;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              resolved = MarilinMotion.resolve(context, MarilinMotion.long);
              return const SizedBox();
            },
          ),
          reduceMotion: true,
        ),
      );
      expect(resolved, Duration.zero);
    });
  });

  group('Appear', () {
    testWidgets('fades in from transparent to fully visible', (tester) async {
      await tester.pumpWidget(_app(const Appear(child: Text('hola'))));
      final appear = find.byType(Appear);
      expect(_opacityOf(tester, appear), 0);

      await tester.pump(MarilinMotion.long);
      expect(_opacityOf(tester, appear), 1);
      expect(find.text('hola'), findsOneWidget);
    });

    testWidgets('a later index starts later (stagger)', (tester) async {
      await tester.pumpWidget(
        _app(
          const Column(
            children: [
              Appear(key: Key('first'), child: Text('a')),
              Appear(key: Key('third'), index: 2, child: Text('c')),
            ],
          ),
        ),
      );
      await tester.pump(MarilinMotion.short);
      final first = _opacityOf(tester, find.byKey(const Key('first')));
      final third = _opacityOf(tester, find.byKey(const Key('third')));
      expect(first, greaterThan(third));

      await tester.pumpAndSettle();
      expect(_opacityOf(tester, find.byKey(const Key('third'))), 1);
    });

    testWidgets('shows the child at once under reduced motion', (tester) async {
      await tester.pumpWidget(
        _app(const Appear(child: Text('hola')), reduceMotion: true),
      );
      expect(_opacityOf(tester, find.byType(Appear)), 1);
    });

    testWidgets('disabled shows the child at once', (tester) async {
      await tester.pumpWidget(
        _app(const Appear(enabled: false, child: Text('hola'))),
      );
      expect(_opacityOf(tester, find.byType(Appear)), 1);
    });

    testWidgets('does not block taps while animating', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _app(
          Appear(
            child: TextButton(onPressed: () => taps++, child: const Text('ok')),
          ),
        ),
      );
      await tester.tap(find.text('ok'));
      expect(taps, 1);
    });
  });

  group('Pressable', () {
    double scaleOf(WidgetTester tester) => tester
        .widget<AnimatedScale>(
          find.descendant(
            of: find.byType(Pressable),
            matching: find.byType(AnimatedScale),
          ),
        )
        .scale;

    testWidgets('shrinks while pressed and springs back on release', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        _app(
          Pressable(
            child: TextButton(onPressed: () => taps++, child: const Text('ok')),
          ),
        ),
      );
      expect(scaleOf(tester), 1);

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('ok')),
      );
      await tester.pump();
      expect(scaleOf(tester), MarilinMotion.pressedScale);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(scaleOf(tester), 1);
      expect(taps, 1, reason: 'the child still receives the tap');
    });

    testWidgets('does not shrink under reduced motion', (tester) async {
      await tester.pumpWidget(
        _app(
          Pressable(
            child: TextButton(onPressed: () {}, child: const Text('ok')),
          ),
          reduceMotion: true,
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('ok')),
      );
      await tester.pump();
      expect(scaleOf(tester), 1);
      await gesture.up();
    });
  });

  group('SkeletonListPlaceholder', () {
    testWidgets('renders skeleton rows announced as loading', (tester) async {
      await tester.pumpWidget(_app(const SkeletonListPlaceholder(rows: 4)));
      expect(_skeletonizer, findsOneWidget);
      expect(find.bySemanticsLabel('Cargando'), findsOneWidget);
      expect(find.byType(SkeletonRow), findsNWidgets(4));
    });

    testWidgets('shimmers when motion is allowed', (tester) async {
      await tester.pumpWidget(_app(const SkeletonListPlaceholder()));
      final effect = tester.widget<Skeletonizer>(_skeletonizer);
      expect(effect.effect, isA<ShimmerEffect>());
    });

    testWidgets('uses a still color under reduced motion', (tester) async {
      await tester.pumpWidget(
        _app(const SkeletonListPlaceholder(), reduceMotion: true),
      );
      final effect = tester.widget<Skeletonizer>(_skeletonizer);
      expect(effect.effect, isA<SolidColorEffect>());
    });
  });

  group('AnimatedProgressBar', () {
    double valueOf(WidgetTester tester) => tester
        .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
        .value!;

    testWidgets('animates from the old value to the new one', (tester) async {
      await tester.pumpWidget(_app(const AnimatedProgressBar(value: 0.2)));
      await tester.pumpAndSettle();
      expect(valueOf(tester), closeTo(0.2, 1e-9));

      await tester.pumpWidget(_app(const AnimatedProgressBar(value: 0.8)));
      await tester.pump(MarilinMotion.short);
      final mid = valueOf(tester);
      expect(mid, greaterThan(0.2));
      expect(mid, lessThan(0.8));

      await tester.pumpAndSettle();
      expect(valueOf(tester), closeTo(0.8, 1e-9));
    });

    testWidgets('jumps to the new value under reduced motion', (tester) async {
      await tester.pumpWidget(
        _app(const AnimatedProgressBar(value: 0.2), reduceMotion: true),
      );
      await tester.pumpWidget(
        _app(const AnimatedProgressBar(value: 0.9), reduceMotion: true),
      );
      await tester.pump();
      expect(valueOf(tester), closeTo(0.9, 1e-9));
    });
  });
}
