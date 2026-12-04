import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/presentation/widgets/container_return_dialog.dart';

const _jug = ContainerType(id: 1, code: 'JUG', label: 'Bidón 20L');
const _siphon = ContainerType(id: 2, code: 'SIPHON', label: 'Sifón 1.5L');
const _skeleton = ContainerType(id: 3, code: 'ESQUELETO', label: 'Esqueleto');

void main() {
  late List<Map<String, int>> confirmed;

  Future<void> pump(
    WidgetTester tester, {
    Map<String, int> custody = const {'JUG': 2, 'SIPHON': 0},
    Map<String, int> initialReturns = const {},
  }) async {
    confirmed = [];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: [MarilinTokens.light]),
        home: Scaffold(
          body: ContainerReturnDialog(
            containerTypes: const [_jug, _siphon],
            custody: custody,
            initialReturns: initialReturns,
            onConfirm: confirmed.add,
          ),
        ),
      ),
    );
  }

  Finder plus(String label) => find.ancestor(
    of: find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(Row)).first,
      matching: find.byTooltip('Sumar'),
    ),
    matching: find.byType(IconButton),
  );

  testWidgets('renders the types under custody by label with the visit '
      'copy, at 0', (tester) async {
    await pump(tester);

    expect(find.text('Registrar Retorno de Envases'), findsOneWidget);
    expect(
      find.text(
        'Ajustá la cantidad de envases vacíos que devuelve el cliente.',
      ),
      findsOneWidget,
    );
    expect(find.text('Bidón 20L'), findsOneWidget);
    // S4: a type the customer does not hold is hidden.
    expect(find.text('Sifón 1.5L'), findsNothing);
    expect(find.text('0'), findsOneWidget);
    expect(find.text('Cancelar'), findsOneWidget);
    expect(find.text('Guardar'), findsOneWidget);
  });

  testWidgets('without custody it says so and saves nothing', (tester) async {
    await pump(tester, custody: const {'JUG': 0});

    expect(find.text('Bidón 20L'), findsNothing);
    expect(find.text('Sifón 1.5L'), findsNothing);
    expect(
      find.text('El cliente no tiene envases en custodia.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Guardar'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('a type can be returned up to the customer custody', (
    tester,
  ) async {
    await pump(tester);

    IconButton plusOf(String label) => tester.widget<IconButton>(plus(label));

    await tester.tap(plus('Bidón 20L'));
    await tester.pump();
    await tester.tap(plus('Bidón 20L'));
    await tester.pump();

    expect(find.text('2'), findsOneWidget);
    expect(plusOf('Bidón 20L').onPressed, isNull);
  });

  testWidgets('confirm hands back the returns per code', (tester) async {
    await pump(tester);

    await tester.tap(plus('Bidón 20L'));
    await tester.pump();
    await tester.tap(find.text('Guardar'));
    await tester.pump();

    expect(confirmed, [
      {'JUG': 1},
    ]);
  });

  testWidgets('initial returns above the custody start at the custody', (
    tester,
  ) async {
    await pump(
      tester,
      custody: const {'JUG': 5, 'SIPHON': 0},
      initialReturns: const {'JUG': 10, 'SIPHON': 4},
    );

    expect(find.text('10'), findsNothing);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('Sifón 1.5L'), findsNothing);
    expect(tester.widget<IconButton>(plus('Bidón 20L')).onPressed, isNull);

    await tester.tap(find.text('Guardar'));
    await tester.pump();

    expect(confirmed, [
      {'JUG': 5},
    ]);
  });

  testWidgets('starts from the initial returns and takes custom copy', (
    tester,
  ) async {
    confirmed = [];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: [MarilinTokens.light]),
        home: Scaffold(
          body: ContainerReturnDialog(
            containerTypes: const [_jug],
            custody: const {'JUG': 5},
            initialReturns: const {'JUG': 3},
            title: 'Retorno de Envases',
            message: 'Confirmá o ajustá.',
            confirmLabel: 'Confirmar',
            onConfirm: confirmed.add,
          ),
        ),
      ),
    );

    expect(find.text('Retorno de Envases'), findsOneWidget);
    expect(find.text('Confirmá o ajustá.'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    await tester.tap(find.byTooltip('Restar'));
    await tester.pump();
    await tester.tap(find.text('Confirmar'));
    await tester.pump();

    expect(confirmed, [
      {'JUG': 2},
    ]);
  });

  group('skeleton', () {
    Future<void> pumpWithSkeleton(
      WidgetTester tester, {
      int skeletons = 0,
    }) async {
      confirmed = [];
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: [MarilinTokens.light]),
          home: Scaffold(
            body: ContainerReturnDialog(
              containerTypes: const [_jug, _skeleton],
              custody: {'JUG': 1, 'ESQUELETO': skeletons},
              onConfirm: confirmed.add,
            ),
          ),
        ),
      );
    }

    testWidgets('is a plain return row: nothing is delivered on a visit', (
      tester,
    ) async {
      await pumpWithSkeleton(tester, skeletons: 1);

      expect(find.text('Esqueleto'), findsOneWidget);
      expect(find.text('Entregar al cliente'), findsNothing);
      expect(find.textContaining('En el camión'), findsNothing);
      expect(find.byTooltip('Sumar'), findsNWidgets(2));
    });

    testWidgets('without skeletons in custody it is hidden', (tester) async {
      await pumpWithSkeleton(tester);

      expect(find.text('Esqueleto'), findsNothing);
      await tester.tap(plus('Bidón 20L'));
      await tester.pump();

      await tester.tap(find.text('Guardar'));
      await tester.pump();

      expect(confirmed, [
        {'JUG': 1},
      ]);
    });

    testWidgets('its return is capped at the custody like any other type', (
      tester,
    ) async {
      confirmed = [];
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: [MarilinTokens.light]),
          home: Scaffold(
            body: ContainerReturnDialog(
              containerTypes: const [_jug, _skeleton],
              custody: const {'JUG': 1, 'ESQUELETO': 2},
              initialReturns: const {'ESQUELETO': 5},
              onConfirm: confirmed.add,
            ),
          ),
        ),
      );

      expect(tester.widget<IconButton>(plus('Esqueleto')).onPressed, isNull);
      await tester.tap(find.text('Guardar'));
      await tester.pump();

      expect(confirmed, [
        {'JUG': 0, 'ESQUELETO': 2},
      ]);
    });
  });
}
