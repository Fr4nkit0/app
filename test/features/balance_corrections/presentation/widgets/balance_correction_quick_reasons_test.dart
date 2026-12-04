import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/balance_corrections/presentation/widgets/balance_correction_sheet.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';

/// S1: the "Motivo" field offers quick reasons that depend on whether the
/// driver corrects the debt or a container type.
void main() {
  const types = [ContainerType(id: 1, code: 'B20', label: 'Bidón 20L')];
  const debtReasons = [
    'Pago no registrado',
    'Error en la carga anterior',
    'Acuerdo con el cliente',
  ];
  const containerReasons = [
    'Conteo en el domicilio',
    'Devolvió envases sin registrar',
    'Entrega no registrada',
  ];

  final saved = <String>[];
  setUp(saved.clear);

  Future<void> pumpSheet(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: BalanceCorrectionSheet(
            debt: 1500,
            containerTypes: types,
            custody: const {'B20': 3},
            onConfirm:
                (target, containerType, productId, counted, reason) async {
                  saved.add(reason);
                },
          ),
        ),
      ),
    );
  }

  final count = find.byKey(BalanceCorrectionSheet.countFieldKey);
  final reason = find.byKey(BalanceCorrectionSheet.reasonFieldKey);
  final confirm = find.widgetWithText(FilledButton, 'Guardar corrección');

  String reasonText(WidgetTester tester) =>
      tester.widget<TextField>(reason).controller!.text;

  Future<void> tapChip(WidgetTester tester, String label) async {
    final chip = find.widgetWithText(ActionChip, label);
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pump();
  }

  testWidgets('the debt offers its reasons and not the container ones', (
    tester,
  ) async {
    await pumpSheet(tester);

    for (final label in debtReasons) {
      expect(find.widgetWithText(ActionChip, label), findsOneWidget);
    }
    for (final label in containerReasons) {
      expect(find.widgetWithText(ActionChip, label), findsNothing);
    }
  });

  testWidgets('a container type offers its reasons and not the debt ones', (
    tester,
  ) async {
    await pumpSheet(tester);
    await tester.tap(find.text('Bidón 20L'));
    await tester.pump();

    for (final label in containerReasons) {
      expect(find.widgetWithText(ActionChip, label), findsOneWidget);
    }
    for (final label in debtReasons) {
      expect(find.widgetWithText(ActionChip, label), findsNothing);
    }
  });

  testWidgets('tapping a reason fills Motivo, enables save and saves it', (
    tester,
  ) async {
    await pumpSheet(tester);
    await tester.enterText(count, '1000');
    await tester.pump();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

    await tapChip(tester, 'Pago no registrado');

    expect(reasonText(tester), 'Pago no registrado');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);

    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pump();
    expect(saved, ['Pago no registrado']);
  });

  testWidgets('a typed reason without quick reasons still saves trimmed', (
    tester,
  ) async {
    await pumpSheet(tester);
    await tester.enterText(count, '1000');
    await tester.enterText(reason, '  contó en casa  ');
    await tester.pump();

    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pump();
    expect(saved, ['contó en casa']);
  });

  testWidgets('a reason is appended with ". " and stays editable', (
    tester,
  ) async {
    await pumpSheet(tester);
    await tester.enterText(reason, 'Habló con la oficina');
    await tester.pump();

    await tapChip(tester, 'Acuerdo con el cliente');
    expect(reasonText(tester), 'Habló con la oficina. Acuerdo con el cliente');

    await tester.enterText(reason, 'Acuerdo con el cliente, 2 cuotas');
    await tester.pump();
    expect(reasonText(tester), 'Acuerdo con el cliente, 2 cuotas');
  });
}
