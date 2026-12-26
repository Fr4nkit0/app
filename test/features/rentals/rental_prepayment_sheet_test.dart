import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/payments/presentation/widgets/transfer_date_field.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/rentals/domain/rental_due_dates.dart';
import 'package:app/features/rentals/domain/rental_prepayment_rules.dart';
import 'package:app/features/rentals/presentation/widgets/rental_prepayment_sheet.dart';

/// Field test 8, S4 and S5: the "Adelantar cuotas" sheet takes a Mixto
/// payment (cash + transfer adding up to the total), shows the coverage
/// the chosen periods leave, and submits itself through the section's
/// callback: progress while saving, inline error with retry on failure,
/// closing only on success.
void main() {
  final now = DateTime(2026, 12, 7, 10);

  /// Next charge 05/12, nothing paid ahead: N periods cover until the day
  /// before 05/12 + N months.
  RentalDueDates coverageFor(int periods) => RentalDueDates(
    paidUntil: '2027-${(periods).toString().padLeft(2, '0')}-04',
    nextDue: '2027-${(periods).toString().padLeft(2, '0')}-05',
  );

  late List<RentalPrepaymentRequest> submitted;
  late Future<void> Function(RentalPrepaymentRequest) onSubmit;
  RentalPrepaymentRequest? result;
  var closed = false;

  setUp(() {
    submitted = [];
    onSubmit = (r) async => submitted.add(r);
    result = null;
    closed = false;
  });

  Future<void> open(WidgetTester tester, {bool showTransferDate = true}) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showRentalPrepaymentSheet(
                  context,
                  periodFee: 43000,
                  today: now,
                  showTransferDate: showTransferDate,
                  coverageFor: coverageFor,
                  onSubmit: (r) => onSubmit(r),
                );
                closed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  FilledButton cta(WidgetTester tester) =>
      tester.widget<FilledButton>(find.byKey(RentalPrepaymentSheet.confirmKey));

  Future<void> chooseMixed(WidgetTester tester) async {
    await tester.tap(
      find.byKey(RentalPrepaymentSheet.methodKey(RentalPrepaymentMethod.mixed)),
    );
    await tester.pump();
  }

  Future<void> typeParts(
    WidgetTester tester,
    String cash,
    String transfer,
  ) async {
    await tester.enterText(find.byKey(RentalPrepaymentSheet.cashKey), cash);
    await tester.enterText(
      find.byKey(RentalPrepaymentSheet.transferKey),
      transfer,
    );
    await tester.pump();
  }

  String? mixedStatus(WidgetTester tester) => tester
      .widget<Text>(find.byKey(RentalPrepaymentSheet.mixedStatusKey))
      .data;

  testWidgets('the hierarchy: title, base fee, stepper, coverage, total, '
      'methods, note and the full-width CTA', (tester) async {
    await open(tester);

    expect(find.text('Adelantar cuotas'), findsOneWidget);
    expect(find.text(r'Cuota $43.000'), findsOneWidget);
    expect(
      find.text('Pagado hasta 04/01 · Próximo vencimiento 05/01'),
      findsOneWidget,
    );
    expect(find.text(r'Total $43.000'), findsOneWidget);
    for (final m in RentalPrepaymentMethod.values) {
      expect(find.byKey(RentalPrepaymentSheet.methodKey(m)), findsOneWidget);
    }
    expect(find.text('Mixto'), findsOneWidget);
    expect(
      find.text('Queda a cuenta del alquiler, no como saldo a favor.'),
      findsOneWidget,
    );
    expect(find.text('Confirmar adelanto'), findsOneWidget);
    final y = [
      find.text(r'Cuota $43.000'),
      find.byKey(RentalPrepaymentSheet.periodsCountKey),
      find.byKey(RentalPrepaymentSheet.coverageKey),
      find.text(r'Total $43.000'),
      find.byKey(RentalPrepaymentSheet.methodKey(RentalPrepaymentMethod.cash)),
      find.text('Queda a cuenta del alquiler, no como saldo a favor.'),
      find.byKey(RentalPrepaymentSheet.confirmKey),
    ].map((f) => tester.getTopLeft(f).dy).toList();
    for (var i = 1; i < y.length; i++) {
      expect(y[i], greaterThan(y[i - 1]), reason: 'item $i');
    }
    final sheetWidth = tester.getSize(find.byType(RentalPrepaymentSheet)).width;
    expect(
      tester.getSize(find.byKey(RentalPrepaymentSheet.confirmKey)).width,
      greaterThan(sheetWidth * 0.8),
    );
  });

  testWidgets('the coverage line follows the stepper', (tester) async {
    await open(tester);

    await tester.tap(find.byKey(RentalPrepaymentSheet.periodsMoreKey));
    await tester.pump();
    await tester.tap(find.byKey(RentalPrepaymentSheet.periodsMoreKey));
    await tester.pump();

    expect(
      find.text('Pagado hasta 04/03 · Próximo vencimiento 05/03'),
      findsOneWidget,
    );
    expect(find.text(r'Total $129.000'), findsOneWidget);

    await tester.tap(find.byKey(RentalPrepaymentSheet.periodsFewerKey));
    await tester.pump();
    expect(
      find.text('Pagado hasta 04/02 · Próximo vencimiento 05/02'),
      findsOneWidget,
    );
  });

  testWidgets('Mixto asks both parts: the CTA stays off with an inline '
      'message until cash + transfer equal the total', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(RentalPrepaymentSheet.periodsMoreKey));
    await tester.pump();
    await chooseMixed(tester);

    expect(find.byKey(RentalPrepaymentSheet.cashKey), findsOneWidget);
    expect(find.byKey(RentalPrepaymentSheet.transferKey), findsOneWidget);
    expect(cta(tester).onPressed, isNull);
    expect(mixedStatus(tester), RentalPrepaymentRules.mixedPartsRequired);

    await typeParts(tester, '86.000', '0');
    expect(cta(tester).onPressed, isNull);
    expect(mixedStatus(tester), RentalPrepaymentRules.mixedPartsRequired);

    await typeParts(tester, '50.000', '30.000');
    expect(cta(tester).onPressed, isNull);
    expect(
      mixedStatus(tester),
      '${RentalPrepaymentRules.mixedMismatch} Faltan \$6.000.',
    );

    await typeParts(tester, '50.000', '40.000');
    expect(cta(tester).onPressed, isNull);
    expect(
      mixedStatus(tester),
      '${RentalPrepaymentRules.mixedMismatch} Sobran \$4.000.',
    );

    await typeParts(tester, '50.000', '36.000');
    expect(cta(tester).onPressed, isNotNull);
    expect(mixedStatus(tester), 'Suma el total del adelanto.');

    await tester.tap(find.byKey(RentalPrepaymentSheet.confirmKey));
    await tester.pumpAndSettle();

    expect(submitted, hasLength(1));
    final r = submitted.single;
    expect(r.periods, 2);
    expect(r.amount, 86000);
    expect(r.method, RentalPrepaymentMethod.mixed);
    expect(r.cashAmount, 50000);
    expect(r.transferAmount, 36000);
    expect(r.transferDate, DateTime(2026, 12, 7));
    expect(closed, isTrue);
    expect(result, r);
  });

  testWidgets('a change of periods in Mixto turns the CTA off again', (
    tester,
  ) async {
    await open(tester);
    await chooseMixed(tester);
    await typeParts(tester, '20.000', '23.000');
    expect(cta(tester).onPressed, isNotNull);

    await tester.tap(find.byKey(RentalPrepaymentSheet.periodsMoreKey));
    await tester.pump();

    expect(cta(tester).onPressed, isNull);
  });

  testWidgets('the transfer date shows on Transferencia and Mixto with the '
      'flag on, never on Efectivo', (tester) async {
    await open(tester);
    expect(find.byKey(TransferDateField.fieldKey), findsNothing);
    await chooseMixed(tester);
    expect(find.byKey(TransferDateField.fieldKey), findsOneWidget);
    await tester.tap(
      find.byKey(
        RentalPrepaymentSheet.methodKey(RentalPrepaymentMethod.transfer),
      ),
    );
    await tester.pump();
    expect(find.byKey(TransferDateField.fieldKey), findsOneWidget);
    expect(find.byKey(RentalPrepaymentSheet.cashKey), findsNothing);
  });

  testWidgets('a single method submits no parts', (tester) async {
    await open(tester, showTransferDate: false);
    await tester.tap(find.byKey(RentalPrepaymentSheet.confirmKey));
    await tester.pumpAndSettle();

    final r = submitted.single;
    expect(r.method, RentalPrepaymentMethod.cash);
    expect(
      [r.cashAmount, r.transferAmount, r.transferDate],
      [null, null, null],
    );
  });

  testWidgets('while saving the CTA shows progress and ignores more taps', (
    tester,
  ) async {
    final pending = Completer<void>();
    var calls = 0;
    onSubmit = (r) {
      calls++;
      return pending.future;
    };
    await open(tester);

    await tester.tap(find.byKey(RentalPrepaymentSheet.confirmKey));
    await tester.pump();

    expect(
      find.descendant(
        of: find.byKey(RentalPrepaymentSheet.confirmKey),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(RentalPrepaymentSheet.confirmKey),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(calls, 1);
    expect(closed, isFalse);

    pending.complete();
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(calls, 1);
  });

  testWidgets('a failure shows inline, the sheet stays open and a retry '
      'submits again', (tester) async {
    var calls = 0;
    onSubmit = (r) async {
      calls++;
      if (calls == 1) {
        throw const ValidationFailure(
          'No se conoce la cuota del alquiler. Sincronizá y reintentá.',
        );
      }
    };
    await open(tester);

    await tester.tap(find.byKey(RentalPrepaymentSheet.confirmKey));
    await tester.pumpAndSettle();

    expect(closed, isFalse);
    expect(find.byKey(RentalPrepaymentSheet.errorKey), findsOneWidget);
    expect(
      find.text('No se conoce la cuota del alquiler. Sincronizá y reintentá.'),
      findsOneWidget,
    );
    expect(cta(tester).onPressed, isNotNull);
    expect(
      find.descendant(
        of: find.byKey(RentalPrepaymentSheet.confirmKey),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );

    await tester.tap(find.byKey(RentalPrepaymentSheet.retryKey));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(closed, isTrue);
  });

  testWidgets('an unexpected failure shows the generic message', (
    tester,
  ) async {
    onSubmit = (r) async => throw StateError('db closed');
    await open(tester);

    await tester.tap(find.byKey(RentalPrepaymentSheet.confirmKey));
    await tester.pumpAndSettle();

    expect(closed, isFalse);
    expect(find.text('No se pudo adelantar. Reintentá.'), findsOneWidget);
  });
}
