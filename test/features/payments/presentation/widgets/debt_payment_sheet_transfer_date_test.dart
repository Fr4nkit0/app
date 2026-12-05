import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/payments/domain/usecases/register_debt_payment.usecase.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/payments/presentation/register_debt_payment.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/payments/presentation/widgets/debt_payment_sheet.dart';
import 'package:app/features/payments/presentation/widgets/transfer_date_field.dart';

/// S1 (#15): "Fecha de la transferencia" on a debt payment by transfer.
final _today = DateTime(2026, 12, 4, 10, 15);

PaymentSplit? _result;

Future<void> _open(WidgetTester tester, {required bool enabled}) async {
  _result = null;
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: const [MarilinTokens.light]),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              _result = await showModalBottomSheet<PaymentSplit>(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                builder: (_) => DebtPaymentSheet(
                  totalDebt: 1000,
                  transferDateEnabled: enabled,
                  today: _today,
                ),
              );
            },
            child: const Text('Abrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Abrir'));
  await tester.pumpAndSettle();
}

Future<void> _select(WidgetTester tester, String method) async {
  await tester.tap(find.byKey(ValueKey('method-card-$method')));
  await tester.pumpAndSettle();
}

Future<void> _payFull(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, 'Pagar deuda completa'));
  await tester.pumpAndSettle();
}

final _field = find.byKey(TransferDateField.fieldKey);

typedef _Call = ({String customerId, PaymentSplit split, String? visitId});

class _FakeRegisterDebtPayment implements RegisterDebtPaymentUseCase {
  final recorded = <_Call>[];

  @override
  Future<void> execute({
    required String customerId,
    required PaymentSplit split,
    String? visitId,
  }) async {
    recorded.add((customerId: customerId, split: split, visitId: visitId));
  }
}

void main() {
  test('the transfer date flag is off by default', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(transferDateEnabledProvider), isFalse);
  });

  group('flag on', () {
    testWidgets('a transfer shows the field set to today and returns it', (
      tester,
    ) async {
      await _open(tester, enabled: true);
      expect(_field, findsNothing);
      await _select(tester, 'Transferencia');

      expect(_field, findsOneWidget);
      expect(find.text('Fecha de la transferencia'), findsOneWidget);
      expect(
        find.descendant(of: _field, matching: find.text('04/12/2026')),
        findsOneWidget,
      );
      await _payFull(tester);

      expect(
        _result,
        PaymentSplit(transfer: 1000, transferDate: DateTime(2026, 12, 4)),
      );
    });

    testWidgets('the picker goes from 30 days before today up to today and '
        'the chosen day is returned', (tester) async {
      await _open(tester, enabled: true);
      await _select(tester, 'Transferencia');
      await tester.tap(_field);
      await tester.pumpAndSettle();

      final picker = tester.widget<DatePickerDialog>(
        find.byType(DatePickerDialog),
      );
      expect(picker.firstDate, DateTime(2026, 11, 4));
      expect(picker.lastDate, DateTime(2026, 12, 4));
      expect(picker.initialDate, DateTime(2026, 12, 4));

      await tester.tap(
        find.descendant(
          of: find.byType(DatePickerDialog),
          matching: find.text('2'),
        ),
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: _field, matching: find.text('02/12/2026')),
        findsOneWidget,
      );
      await _payFull(tester);

      expect(
        _result,
        PaymentSplit(transfer: 1000, transferDate: DateTime(2026, 12, 2)),
      );
    });

    testWidgets('cash hides the field and returns no date', (tester) async {
      await _open(tester, enabled: true);
      await _select(tester, 'Efectivo');

      expect(_field, findsNothing);
      await _payFull(tester);

      expect(_result, const PaymentSplit(cash: 1000));
    });

    testWidgets('a mixed payment shows the field and dates its transfer '
        'part', (tester) async {
      await _open(tester, enabled: true);
      await _select(tester, 'Mixto');
      expect(_field, findsOneWidget);

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '600');
      await tester.enterText(fields.at(1), '400');
      await tester.pump();
      await _payFull(tester);

      expect(
        _result,
        PaymentSplit(
          cash: 600,
          transfer: 400,
          transferDate: DateTime(2026, 12, 4),
        ),
      );
    });

    testWidgets('a mixed payment all in cash returns no date', (tester) async {
      await _open(tester, enabled: true);
      await _select(tester, 'Mixto');

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '1000');
      await tester.pump();
      await _payFull(tester);

      expect(_result, const PaymentSplit(cash: 1000));
    });
  });

  testWidgets('flag off: a transfer shows no field and returns no date', (
    tester,
  ) async {
    await _open(tester, enabled: false);
    await _select(tester, 'Transferencia');

    expect(_field, findsNothing);
    expect(find.text('Fecha de la transferencia'), findsNothing);
    await _payFull(tester);

    expect(_result, const PaymentSplit(transfer: 1000));
  });

  group('registerDebtPayment', () {
    Future<_FakeRegisterDebtPayment> pump(
      WidgetTester tester, {
      List overrides = const [],
    }) async {
      final fake = _FakeRegisterDebtPayment();
      tester.view.physicalSize = const Size(900, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registerDebtPaymentUseCaseProvider.overrideWithValue(fake),
            clockProvider.overrideWithValue(() => _today),
            ...overrides.cast(),
          ],
          child: MaterialApp(
            theme: ThemeData(extensions: const [MarilinTokens.light]),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () => registerDebtPayment(
                    context,
                    ref,
                    customer: Customer(
                      id: 'c1',
                      name: 'Ana',
                      addresses: const [],
                      preferences: const [],
                    ),
                    debt: 1000,
                  ),
                  child: const Text('Pagar'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Pagar'));
      await tester.pumpAndSettle();
      return fake;
    }

    Future<void> payFullByTransfer(WidgetTester tester) async {
      await _select(tester, 'Transferencia');
      await _payFull(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
    }

    testWidgets('with the flag on the transfer goes with today', (
      tester,
    ) async {
      final fake = await pump(
        tester,
        overrides: [transferDateEnabledProvider.overrideWithValue(true)],
      );
      expect(find.text('Fecha de la transferencia'), findsNothing);
      await _select(tester, 'Transferencia');
      expect(_field, findsOneWidget);
      await _payFull(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));

      expect(
        fake.recorded.single.split,
        PaymentSplit(transfer: 1000, transferDate: DateTime(2026, 12, 4)),
      );
    });

    testWidgets('by default (flag off) there is no field and no date', (
      tester,
    ) async {
      final fake = await pump(tester);
      await payFullByTransfer(tester);

      expect(fake.recorded.single.split, const PaymentSplit(transfer: 1000));
    });
  });
}
