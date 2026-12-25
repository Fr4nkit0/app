import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/app.theme.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/widgets/customer_card.dart';

void main() {
  Widget host(Widget child) => MaterialApp(
    theme: AppTheme.lightTheme,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );

  /// The connecting line of the rail.
  Positioned rail(WidgetTester tester) => tester.widget<Positioned>(
    find.descendant(
      of: find.byType(CustomerCard),
      matching: find.byType(Positioned),
    ),
  );

  testWidgets('shows the order, name, address, time and its slots', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        CustomerCard(
          order: 7,
          name: 'Ana Pérez',
          address: 'Belgrano 1200, Centro',
          timeLabel: '09:00 – 12:00',
          labels: const [Text('Sin ubicar')],
          meta: const [Text('Próxima')],
          trailing: const Icon(Icons.call_rounded),
          onTap: () {},
        ),
      ),
    );

    for (final text in [
      '7',
      'Ana Pérez',
      'Belgrano 1200, Centro',
      '09:00 – 12:00',
      'Sin ubicar',
      'Próxima',
    ]) {
      expect(find.text(text, findRichText: true), findsOneWidget, reason: text);
    }
    expect(find.byIcon(Icons.call_rounded), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('7')).style?.color,
      MarilinColors.brandBlue,
    );
  });

  testWidgets('the fallback badge shows without an order', (tester) async {
    await tester.pumpWidget(
      host(
        CustomerCard(
          name: 'Ana',
          address: 'Sin dirección',
          badgeFallback: const Icon(Icons.check_rounded),
          onTap: () {},
        ),
      ),
    );

    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
  });

  testWidgets('tapping the card calls onTap; the trailing slot does not', (
    tester,
  ) async {
    var taps = 0;
    var trailingTaps = 0;
    await tester.pumpWidget(
      host(
        CustomerCard(
          order: 1,
          name: 'Ana',
          address: 'Belgrano 1',
          trailing: IconButton(
            tooltip: 'Llamar',
            icon: const Icon(Icons.call_rounded),
            onPressed: () => trailingTaps++,
          ),
          onTap: () => taps++,
        ),
      ),
    );

    await tester.tap(find.text('Ana'));
    expect(taps, 1);
    await tester.tap(find.byTooltip('Llamar'));
    expect(trailingTaps, 1);
    expect(taps, 1);
  });

  testWidgets('the rail line closes at the first and last cards', (
    tester,
  ) async {
    Future<void> pump({bool isFirst = false, bool isLast = false}) =>
        tester.pumpWidget(
          host(
            CustomerCard(
              order: 1,
              name: 'Ana',
              address: 'Belgrano 1',
              isFirst: isFirst,
              isLast: isLast,
              onTap: () {},
            ),
          ),
        );

    await pump();
    expect((rail(tester).top, rail(tester).bottom), (0, 0));
    await pump(isFirst: true);
    expect((rail(tester).top, rail(tester).bottom), (28, 0));
    await pump(isLast: true);
    expect((rail(tester).top, rail(tester).bottom), (0, 28));
  });

  testWidgets('a done card strikes the name through', (tester) async {
    await tester.pumpWidget(
      host(
        CustomerCard(
          order: 1,
          name: 'Ana',
          address: 'Belgrano 1',
          tone: CustomerCardTone.done,
          mutedName: true,
          struckThrough: true,
          onTap: () {},
        ),
      ),
    );

    final name = tester.widget<Text>(find.text('Ana'));
    expect(name.textSpan?.style?.decoration, TextDecoration.lineThrough);
  });
}
