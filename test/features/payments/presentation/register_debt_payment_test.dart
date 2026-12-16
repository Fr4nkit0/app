import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/providers/online_provider.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/payment_links/data/remote/payment_links_remote.dart';
import 'package:app/features/payment_links/data/repositories/paid_link_payment_repository.dart';
import 'package:app/features/payment_links/domain/models/payment_link.dart';
import 'package:app/features/payment_links/presentation/payment_link_screen.dart';
import 'package:app/features/payment_links/presentation/providers/payment_link_providers.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/payments/domain/usecases/register_debt_payment.usecase.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/payments/presentation/register_debt_payment.dart';
import 'package:app/features/payments/presentation/widgets/confirm_debt_payment.dart';

typedef _Call = ({String customerId, PaymentSplit split, String? visitId});

class _FakeRegisterDebtPayment implements RegisterDebtPaymentUseCase {
  _FakeRegisterDebtPayment({this.failure});

  final Object? failure;
  final recorded = <_Call>[];

  @override
  Future<void> execute({
    required String customerId,
    required PaymentSplit split,
    String? visitId,
  }) async {
    recorded.add((customerId: customerId, split: split, visitId: visitId));
    if (failure case final failure?) throw failure;
  }
}

/// Answers every link with a pending one of the amount asked.
class _FakeLinks implements PaymentLinksRemote {
  final createCalls = <({PaymentLinkPurpose purpose, int? amount})>[];

  @override
  Future<PaymentLink> create({
    required int serverCustomerId,
    required PaymentLinkPurpose purpose,
    String? saleUuid,
    int? amount,
  }) async {
    createCalls.add((purpose: purpose, amount: amount));
    return PaymentLink(
      uuid: 'link-1',
      initPoint: 'https://mp.test/link-1',
      amount: amount ?? 0,
      status: PaymentLinkStatus.pending,
    );
  }

  @override
  Future<PaymentLink> fetch(String uuid) async => PaymentLink(
    uuid: uuid,
    initPoint: 'https://mp.test/link-1',
    amount: createCalls.last.amount ?? 0,
    status: PaymentLinkStatus.pending,
  );

  @override
  Future<PaymentLink> cancel(String uuid) => throw UnimplementedError();
}

class _FakePaidLinks implements PaidLinkPaymentRepository {
  @override
  Future<int?> serverCustomerId(String customerId) async => 29;

  @override
  Future<bool> hasPayment(int serverId) async => false;

  @override
  Future<void> store(PaidLinkPaymentRecord record) async {}
}

final _customer = Customer(
  id: 'c1',
  name: 'Kiosco Norte',
  addresses: const [],
  preferences: const [],
);

Future<void> _pump(
  WidgetTester tester,
  _FakeRegisterDebtPayment fake, {
  bool mercadoPagoEnabled = false,
  bool online = true,
  _FakeLinks? links,
}) async {
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        registerDebtPaymentUseCaseProvider.overrideWithValue(fake),
        mercadoPagoLinksEnabledProvider.overrideWithValue(mercadoPagoEnabled),
        isOnlineProvider.overrideWithValue(() async => online),
        paymentLinksRemoteProvider.overrideWithValue(links ?? _FakeLinks()),
        paidLinkPaymentRepositoryProvider.overrideWithValue(_FakePaidLinks()),
        transactionRunnerProvider.overrideWithValue(
          <T>(Future<T> Function() action) => action(),
        ),
        paymentLinkPushPendingProvider.overrideWithValue(() async {}),
      ],
      child: MaterialApp(
        theme: ThemeData(extensions: const [MarilinTokens.light]),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => registerDebtPayment(
                context,
                ref,
                customer: _customer,
                debt: 1000,
                visitId: 'v1',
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
}

/// Enters 400 in cash and taps "Registrar monto ingresado"; the
/// confirmation stays open.
Future<void> _enterCash(WidgetTester tester) async {
  await tester.tap(find.text('Efectivo'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), '400');
  await tester.pump();
  await tester.tap(find.text('Registrar monto ingresado'));
  await tester.pumpAndSettle();
}

Future<void> _confirm(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
  await tester.pumpAndSettle();
}

Future<void> _payCash(WidgetTester tester) async {
  await _enterCash(tester);
  await _confirm(tester);
}

void main() {
  testWidgets('success records the payment and shows the success toast', (
    tester,
  ) async {
    final fake = _FakeRegisterDebtPayment();
    await _pump(tester, fake);
    await _payCash(tester);

    final call = fake.recorded.single;
    expect(call.customerId, 'c1');
    expect(call.split, const PaymentSplit(cash: 400));
    expect(call.visitId, 'v1');
    expect(find.text('Pago registrado con éxito'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('error shows the error toast', (tester) async {
    final fake = _FakeRegisterDebtPayment(
      failure: StorageFailure(Exception('boom')),
    );
    await _pump(tester, fake);
    await _payCash(tester);

    expect(fake.recorded, hasLength(1));
    expect(find.text('No se guardó el pago. Reintentá.'), findsOneWidget);
    expect(find.text('Pago registrado con éxito'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a rejected payment shows the rule message', (tester) async {
    final fake = _FakeRegisterDebtPayment(
      failure: const ValidationFailure('Ingresá un monto mayor a 0.'),
    );
    await _pump(tester, fake);
    await _payCash(tester);

    expect(find.text('Ingresá un monto mayor a 0.'), findsOneWidget);
    expect(find.text('No se guardó el pago. Reintentá.'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a mixed payment passes both parts of the split', (tester) async {
    final fake = _FakeRegisterDebtPayment();
    await _pump(tester, fake);
    await tester.tap(find.text('Mixto'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '600');
    await tester.enterText(fields.at(1), '400');
    await tester.pump();
    await tester.tap(find.text('Registrar monto ingresado'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(
        '¿Registrar cobro de \$1.000 (\$600 en efectivo y \$400 por '
        'transferencia)? Salda la deuda.',
      ),
      findsOneWidget,
    );
    await _confirm(tester);

    final call = fake.recorded.single;
    expect(call.split, const PaymentSplit(cash: 600, transfer: 400));
    expect(call.visitId, 'v1');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('cancel registers nothing', (tester) async {
    final fake = _FakeRegisterDebtPayment();
    await _pump(tester, fake);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    expect(fake.recorded, isEmpty);
    expect(find.text('Pago registrado con éxito'), findsNothing);
  });

  group('confirmation before saving (S1)', () {
    testWidgets('shows the amount, the method and the debt left; cancel '
        'saves nothing', (tester) async {
      final fake = _FakeRegisterDebtPayment();
      await _pump(tester, fake);
      await _enterCash(tester);

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          '¿Registrar cobro de \$400 en efectivo? Queda debiendo \$600.',
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(TextButton, 'Cancelar'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Confirmar'), findsOneWidget);
      expect(fake.recorded, isEmpty);

      await tester.tap(find.widgetWithText(TextButton, 'Cancelar'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(fake.recorded, isEmpty);
      expect(find.text('Pago registrado con éxito'), findsNothing);
    });

    testWidgets('confirm saves once', (tester) async {
      final fake = _FakeRegisterDebtPayment();
      await _pump(tester, fake);
      await _enterCash(tester);
      await _confirm(tester);

      expect(fake.recorded, hasLength(1));
      expect(fake.recorded.single.split, const PaymentSplit(cash: 400));
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Pago registrado con éxito'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('"Pagar deuda completa" asks too, saying it settles the '
        'debt', (tester) async {
      final fake = _FakeRegisterDebtPayment();
      await _pump(tester, fake);
      await tester.tap(find.text('Transferencia'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pagar deuda completa'));
      await tester.pumpAndSettle();

      expect(
        find.bySemanticsLabel(
          '¿Registrar cobro de \$1.000 por transferencia? Salda la deuda.',
        ),
        findsOneWidget,
      );
      final dialog = find.byType(AlertDialog);
      for (final text in [
        'Confirmar cobro',
        '\$1.000',
        'Por transferencia',
        'Salda la deuda',
      ]) {
        expect(
          find.descendant(of: dialog, matching: find.text(text)),
          findsOneWidget,
        );
      }
      expect(fake.recorded, isEmpty);
      await _confirm(tester);
      expect(fake.recorded.single.split, const PaymentSplit(transfer: 1000));
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('debtPaymentQuestion', () {
    test('cash, partial', () {
      expect(
        debtPaymentQuestion(const PaymentSplit(cash: 40000), remaining: 3000),
        '¿Registrar cobro de \$40.000 en efectivo? Queda debiendo \$3.000.',
      );
    });

    test('transfer, settling it', () {
      expect(
        debtPaymentQuestion(const PaymentSplit(transfer: 43000), remaining: 0),
        '¿Registrar cobro de \$43.000 por transferencia? Salda la deuda.',
      );
    });

    test('mixed, with both parts', () {
      expect(
        debtPaymentQuestion(
          const PaymentSplit(cash: 25000, transfer: 15000),
          remaining: 3000,
        ),
        '¿Registrar cobro de \$40.000 (\$25.000 en efectivo y \$15.000 por '
        'transferencia)? Queda debiendo \$3.000.',
      );
    });
  });

  group('Mercado Pago QR (S2, S3)', () {
    const qrButton = 'Cobrar con QR de Mercado Pago';

    /// Lets routes and futures finish; the QR screen's spinner never
    /// settles.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('online with the flag on, Transferencia offers the QR', (
      tester,
    ) async {
      await _pump(tester, _FakeRegisterDebtPayment(), mercadoPagoEnabled: true);
      await tester.tap(find.text('Transferencia'));
      await tester.pumpAndSettle();

      expect(find.text(qrButton), findsOneWidget);
    });

    testWidgets('offline the sheet shows no QR button', (tester) async {
      await _pump(
        tester,
        _FakeRegisterDebtPayment(),
        mercadoPagoEnabled: true,
        online: false,
      );
      for (final method in ['Transferencia', 'Mixto']) {
        await tester.tap(find.text(method));
        await tester.pumpAndSettle();
        expect(find.text(qrButton), findsNothing, reason: method);
      }
    });

    testWidgets('with the flag off the sheet shows no QR button', (
      tester,
    ) async {
      await _pump(tester, _FakeRegisterDebtPayment());
      for (final method in ['Transferencia', 'Mixto']) {
        await tester.tap(find.text(method));
        await tester.pumpAndSettle();
        expect(find.text(qrButton), findsNothing, reason: method);
      }
    });

    testWidgets('a QR transfer opens the QR screen for that part of the '
        'balance, with no manual confirmation and nothing recorded', (
      tester,
    ) async {
      final fake = _FakeRegisterDebtPayment();
      final links = _FakeLinks();
      await _pump(tester, fake, mercadoPagoEnabled: true, links: links);
      await tester.tap(find.text('Transferencia'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '300');
      await tester.pump();
      await tester.tap(find.text(qrButton));
      await settle(tester);

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(PaymentLinkScreen), findsOneWidget);
      final screen = tester.widget<PaymentLinkScreen>(
        find.byType(PaymentLinkScreen),
      );
      expect(screen.request.customerId, 'c1');
      expect(screen.request.saleId, isNull);
      expect(screen.request.amount, 300);
      expect(screen.customerName, 'Kiosco Norte');
      expect(links.createCalls.single, (
        purpose: PaymentLinkPurpose.balance,
        amount: 300,
      ));
      expect(fake.recorded, isEmpty);

      await tester.tap(find.text('Cerrar'));
      await settle(tester);
      expect(find.byType(PaymentLinkScreen), findsNothing);
      expect(fake.recorded, isEmpty);
    });

    testWidgets('a Mixto QR asks for the cash part, registers it and then '
        'opens the QR for the transfer part', (tester) async {
      final fake = _FakeRegisterDebtPayment();
      final links = _FakeLinks();
      await _pump(tester, fake, mercadoPagoEnabled: true, links: links);
      await tester.tap(find.text('Mixto'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '600');
      await tester.enterText(fields.at(1), '300');
      await tester.pump();
      await tester.tap(find.text(qrButton));
      await tester.pumpAndSettle();

      expect(
        find.bySemanticsLabel(
          '¿Registrar cobro de \$600 en efectivo? Queda debiendo \$400.',
        ),
        findsOneWidget,
      );
      expect(fake.recorded, isEmpty);
      await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
      await settle(tester);

      final call = fake.recorded.single;
      expect(call.split, const PaymentSplit(cash: 600));
      expect(call.split.transfer, 0);
      expect(call.visitId, 'v1');
      expect(find.byType(PaymentLinkScreen), findsOneWidget);
      expect(links.createCalls.single.amount, 300);

      await tester.tap(find.text('Cerrar'));
      await settle(tester);
      expect(find.text('Pago registrado con éxito'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a Mixto QR whose cash part is not confirmed opens no QR', (
      tester,
    ) async {
      final fake = _FakeRegisterDebtPayment();
      final links = _FakeLinks();
      await _pump(tester, fake, mercadoPagoEnabled: true, links: links);
      await tester.tap(find.text('Mixto'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '600');
      await tester.enterText(fields.at(1), '300');
      await tester.pump();
      await tester.tap(find.text(qrButton));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancelar'));
      await tester.pumpAndSettle();

      expect(fake.recorded, isEmpty);
      expect(find.byType(PaymentLinkScreen), findsNothing);
      expect(links.createCalls, isEmpty);
    });

    testWidgets('a Mixto QR whose cash part fails to save opens no QR', (
      tester,
    ) async {
      final fake = _FakeRegisterDebtPayment(
        failure: StorageFailure(Exception('boom')),
      );
      final links = _FakeLinks();
      await _pump(tester, fake, mercadoPagoEnabled: true, links: links);
      await tester.tap(find.text('Mixto'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '600');
      await tester.enterText(fields.at(1), '300');
      await tester.pump();
      await tester.tap(find.text(qrButton));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
      await tester.pumpAndSettle();

      expect(find.text('No se guardó el pago. Reintentá.'), findsOneWidget);
      expect(find.byType(PaymentLinkScreen), findsNothing);
      expect(links.createCalls, isEmpty);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('online with the flag on, a manual transfer still asks and '
        'records it (S3)', (tester) async {
      final fake = _FakeRegisterDebtPayment();
      await _pump(tester, fake, mercadoPagoEnabled: true);
      await tester.tap(find.text('Transferencia'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pagar deuda completa'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
      await tester.pumpAndSettle();

      expect(fake.recorded.single.split, const PaymentSplit(transfer: 1000));
      expect(find.byType(PaymentLinkScreen), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
