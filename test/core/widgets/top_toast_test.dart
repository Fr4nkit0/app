import 'package:app/core/theme/app.theme.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpHost(
    WidgetTester tester,
    void Function(BuildContext) fire, {
    bool reduceMotion = false,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => fire(context),
              child: const Text('fire'),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('showError keeps its message for 5 seconds', (tester) async {
    await pumpHost(tester, (c) => TopToast.showError(c, 'Algo falló'));
    await tester.tap(find.text('fire'));
    await tester.pump();

    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Algo falló'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Algo falló'), findsNothing);
  });

  testWidgets('showSuccess accepts a custom duration', (tester) async {
    await pumpHost(
      tester,
      (c) => TopToast.showSuccess(
        c,
        'Listo',
        duration: const Duration(seconds: 1),
      ),
    );
    await tester.tap(find.text('fire'));
    await tester.pump();

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Listo'), findsNothing);
  });

  testWidgets('under reduced motion the toast leaves at once when its time is '
      'up (S1)', (tester) async {
    await pumpHost(
      tester,
      (c) => TopToast.showInfo(c, 'Guardado'),
      reduceMotion: true,
    );
    await tester.tap(find.text('fire'));
    await tester.pump();
    expect(find.text('Guardado'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('Guardado'), findsNothing);
  });
}
