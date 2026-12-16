import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/payment_links/data/remote/payment_links_remote.dart';
import 'package:app/features/payment_links/data/repositories/paid_link_payment_repository.dart';
import 'package:app/features/payment_links/domain/models/payment_link.dart';
import 'package:app/features/payment_links/domain/payment_link_charge.dart';
import 'package:app/features/payment_links/domain/payment_link_failure.dart';
import 'package:app/features/payment_links/presentation/payment_link_screen.dart';
import 'package:app/features/payment_links/presentation/providers/payment_link_providers.dart';

PaymentLink _link(PaymentLinkStatus status, {PaidLinkPayment? payment}) =>
    PaymentLink(
      uuid: 'link-1',
      initPoint: 'https://mp.test/link-1',
      amount: 5400,
      status: status,
      payment: payment,
    );

PaidLinkPayment _payment({bool needsReview = false}) => PaidLinkPayment(
  serverId: 901,
  amount: 5400,
  paidAt: DateTime.utc(2026, 12, 16, 13),
  needsReview: needsReview,
);

class _FakeRemote implements PaymentLinksRemote {
  /// Answers of [create], in order; a [PaymentLinkFailure] is thrown.
  final creates = <Object>[];

  /// Answers of [fetch]; the last one repeats.
  final fetches = <Object>[];
  Object cancelAnswer = _link(PaymentLinkStatus.cancelled);

  final createCalls = <Map<String, Object?>>[];
  final cancelCalls = <String>[];

  static PaymentLink _answer(Object answer) =>
      answer is PaymentLink ? answer : throw answer;

  @override
  Future<PaymentLink> create({
    required int serverCustomerId,
    required PaymentLinkPurpose purpose,
    String? saleUuid,
    int? amount,
  }) async {
    createCalls.add({
      'customer': serverCustomerId,
      'purpose': purpose,
      'amount': amount,
    });
    return _answer(creates.removeAt(0));
  }

  @override
  Future<PaymentLink> fetch(String uuid) async {
    if (fetches.isEmpty) return _link(PaymentLinkStatus.pending);
    return _answer(fetches.length > 1 ? fetches.removeAt(0) : fetches.first);
  }

  @override
  Future<PaymentLink> cancel(String uuid) async {
    cancelCalls.add(uuid);
    return _answer(cancelAnswer);
  }
}

class _FakeRepository implements PaidLinkPaymentRepository {
  final stored = <PaidLinkPaymentRecord>[];

  @override
  Future<int?> serverCustomerId(String customerId) async => 29;

  @override
  Future<bool> hasPayment(int serverId) async =>
      stored.any((r) => r.serverId == serverId);

  @override
  Future<void> store(PaidLinkPaymentRecord record) async => stored.add(record);
}

const _request = PaymentLinkRequest.balance(customerId: 'c-1', amount: 5400);

late _FakeRemote _remote;
late _FakeRepository _repository;
bool? _result;
bool _closed = false;

Future<void> _open(WidgetTester tester) async {
  _result = null;
  _closed = false;
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        paymentLinksRemoteProvider.overrideWithValue(_remote),
        paidLinkPaymentRepositoryProvider.overrideWithValue(_repository),
        transactionRunnerProvider.overrideWithValue(
          <T>(Future<T> Function() action) => action(),
        ),
        paymentLinkPushPendingProvider.overrideWithValue(() async {}),
      ],
      child: MaterialApp(
        theme: ThemeData(extensions: const [MarilinTokens.light]),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                _result = await PaymentLinkScreen.open(
                  context,
                  request: _request,
                  customerName: 'Kiosco Norte',
                );
                _closed = true;
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Abrir'));
  await tester.pump();
  await tester.pump();
  await _settle(tester);
}

/// Lets routes, dialogs and futures finish; the spinner of a waiting link
/// never settles, so `pumpAndSettle` cannot be used.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Lets the screen ask the server once more.
Future<void> _poll(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 4));
  await _settle(tester);
}

void main() {
  setUp(() {
    _remote = _FakeRemote();
    _repository = _FakeRepository();
  });

  testWidgets('a pending link shows its QR, the customer and the amount', (
    tester,
  ) async {
    _remote.creates.add(_link(PaymentLinkStatus.pending));
    await _open(tester);

    expect(_remote.createCalls.single, {
      'customer': 29,
      'purpose': PaymentLinkPurpose.balance,
      'amount': 5400,
    });
    final qr = tester.widget<QrImageView>(find.byType(QrImageView));
    expect(qr.backgroundColor, Colors.white);
    expect(find.text('Kiosco Norte'), findsWidgets);
    expect(find.text('\$5.400'), findsOneWidget);
    expect(find.text('Esperando el pago…'), findsOneWidget);
    expect(find.text('Copiar link'), findsOneWidget);
    expect(find.text('Anular link'), findsOneWidget);
    expect(
      find.text(
        'Si cerrás, el link sigue vigente y el pago aparece cuando el '
        'cliente lo pague.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows "Generando link…" while the link is created', (
    tester,
  ) async {
    _remote.creates.add(_link(PaymentLinkStatus.pending));
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          paymentLinksRemoteProvider.overrideWithValue(_remote),
          paidLinkPaymentRepositoryProvider.overrideWithValue(_repository),
          transactionRunnerProvider.overrideWithValue(
            <T>(Future<T> Function() action) => action(),
          ),
          paymentLinkPushPendingProvider.overrideWithValue(() async {}),
        ],
        child: MaterialApp(
          theme: ThemeData(extensions: const [MarilinTokens.light]),
          home: const PaymentLinkScreen(
            request: _request,
            customerName: 'Kiosco Norte',
          ),
        ),
      ),
    );

    expect(find.text('Generando link…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await _settle(tester);
    expect(find.byType(QrImageView), findsOneWidget);
  });

  testWidgets('"Copiar link" puts the link on the clipboard', (tester) async {
    final copied = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') copied.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    _remote.creates.add(_link(PaymentLinkStatus.pending));
    await _open(tester);

    await tester.tap(find.text('Copiar link'));
    await _settle(tester);

    expect(copied, [
      {'text': 'https://mp.test/link-1'},
    ]);
    expect(find.text('Link copiado'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a paid link stores the payment, shows it and pops true on '
      '"Listo"', (tester) async {
    _remote.creates.add(_link(PaymentLinkStatus.pending));
    _remote.fetches.add(_link(PaymentLinkStatus.paid, payment: _payment()));
    await _open(tester);
    await _poll(tester);

    expect(find.text('Pago recibido'), findsOneWidget);
    expect(find.text('\$5.400'), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('La oficina va a revisar este pago'), findsNothing);
    expect(_repository.stored.single.serverId, 901);
    expect(_repository.stored.single.customerId, 'c-1');

    await tester.tap(find.text('Listo'));
    await _settle(tester);

    expect(_closed, isTrue);
    expect(_result, isTrue);
  });

  testWidgets('going back from a paid link also pops true', (tester) async {
    _remote.creates.add(_link(PaymentLinkStatus.paid, payment: _payment()));
    await _open(tester);

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    await navigator.maybePop();
    await _settle(tester);

    expect(_closed, isTrue);
    expect(_result, isTrue);
  });

  testWidgets('a paid link the office has to review says so', (tester) async {
    _remote.creates.add(
      _link(PaymentLinkStatus.paid, payment: _payment(needsReview: true)),
    );
    await _open(tester);

    expect(find.text('Pago recibido'), findsOneWidget);
    expect(find.text('La oficina va a revisar este pago'), findsOneWidget);
  });

  testWidgets('a failed creation shows its message and "Reintentar" tries '
      'again', (tester) async {
    _remote.creates
      ..add(const PaymentLinkDisabled())
      ..add(_link(PaymentLinkStatus.pending));
    await _open(tester);

    expect(find.text(const PaymentLinkDisabled().message), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('Cerrar'), findsOneWidget);

    await tester.tap(find.text('Reintentar'));
    await _settle(tester);

    expect(_remote.createCalls, hasLength(2));
    expect(find.byType(QrImageView), findsOneWidget);
  });

  testWidgets('"Cerrar" after a failed creation pops false', (tester) async {
    _remote.creates.add(const PaymentLinkOffline());
    await _open(tester);

    await tester.tap(find.text('Cerrar'));
    await _settle(tester);

    expect(_closed, isTrue);
    expect(_result, isFalse);
  });

  testWidgets('"Cerrar" on a pending link pops false and cancels nothing', (
    tester,
  ) async {
    _remote.creates.add(_link(PaymentLinkStatus.pending));
    await _open(tester);

    await tester.tap(find.text('Cerrar'));
    await _settle(tester);

    expect(_closed, isTrue);
    expect(_result, isFalse);
    expect(_remote.cancelCalls, isEmpty);
  });

  testWidgets('"Anular link" asks first; "Volver" keeps the link', (
    tester,
  ) async {
    _remote.creates.add(_link(PaymentLinkStatus.pending));
    await _open(tester);

    await tester.tap(find.text('Anular link'));
    await _settle(tester);

    expect(find.text('¿Anular el link?'), findsOneWidget);
    await tester.tap(find.text('Volver'));
    await _settle(tester);

    expect(_remote.cancelCalls, isEmpty);
    expect(find.byType(QrImageView), findsOneWidget);
  });

  testWidgets('confirming "Anular" cancels the link on the server', (
    tester,
  ) async {
    _remote.creates.add(_link(PaymentLinkStatus.pending));
    await _open(tester);

    await tester.tap(find.text('Anular link'));
    await _settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Anular'));
    await _settle(tester);

    expect(_remote.cancelCalls, ['link-1']);
    expect(find.text('Link anulado'), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('Anular link'), findsNothing);
  });

  testWidgets('a failed cancellation shows why and keeps the QR', (
    tester,
  ) async {
    _remote.creates.add(_link(PaymentLinkStatus.pending));
    _remote.cancelAnswer = const PaymentLinkOffline();
    await _open(tester);

    await tester.tap(find.text('Anular link'));
    await _settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Anular'));
    await _settle(tester);

    expect(find.text(const PaymentLinkOffline().message), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
  });

  testWidgets('an expired link says so, shows no QR and closes with false', (
    tester,
  ) async {
    _remote.creates.add(_link(PaymentLinkStatus.expired));
    await _open(tester);

    expect(find.text('El link venció'), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('Anular link'), findsNothing);

    await tester.tap(find.text('Cerrar'));
    await _settle(tester);

    expect(_result, isFalse);
  });

  testWidgets('an expired link that turns paid shows the payment (L6)', (
    tester,
  ) async {
    _remote.creates.add(_link(PaymentLinkStatus.expired));
    _remote.fetches.add(_link(PaymentLinkStatus.paid, payment: _payment()));
    await _open(tester);
    await _poll(tester);

    expect(find.text('Pago recibido'), findsOneWidget);
    expect(_repository.stored, hasLength(1));
  });
}
