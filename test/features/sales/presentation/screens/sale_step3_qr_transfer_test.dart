import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/providers/online_provider.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payment_links/data/remote/payment_links_remote.dart';
import 'package:app/features/payment_links/data/repositories/paid_link_payment_repository.dart';
import 'package:app/features/payment_links/domain/models/payment_link.dart';
import 'package:app/features/payment_links/presentation/payment_link_screen.dart';
import 'package:app/features/payment_links/presentation/providers/payment_link_providers.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/presentation/widgets/transfer_date_field.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/domain/models/sale_draft_state.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';
import 'package:app/features/sales/presentation/providers/register_sale_usecase_provider.dart';
import 'package:app/features/sales/presentation/providers/sale_draft_provider.dart';
import 'package:app/features/sales/presentation/screens/sale_step3_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/container_types.dart';
import '../../../../support/real_fonts.dart';

/// The sale step offers the Mercado Pago QR for the transfer part (S2, S3,
/// S4, S10): a sale of 6500.
class _FakeRegisterSale implements RegisterSaleUseCase {
  final sales = <Sale>[];

  @override
  Future<void> execute(
    Sale sale, {
    Payment? payment,
    List<ContainerMovement>? containerMovements,
    int debtAmount = 0,
  }) async {
    sales.add(sale);
  }
}

/// Answers every link with a pending one of the amount the app expects.
class _FakeLinks implements PaymentLinksRemote {
  final createCalls = <({PaymentLinkPurpose purpose, String? saleUuid})>[];

  static PaymentLink _pending(String uuid) => PaymentLink(
    uuid: uuid,
    initPoint: 'https://mp.test/$uuid',
    amount: 6500,
    status: PaymentLinkStatus.pending,
  );

  @override
  Future<PaymentLink> create({
    required int serverCustomerId,
    required PaymentLinkPurpose purpose,
    String? saleUuid,
    int? amount,
  }) async {
    createCalls.add((purpose: purpose, saleUuid: saleUuid));
    return _pending('link-1');
  }

  @override
  Future<PaymentLink> fetch(String uuid) async => _pending(uuid);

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

class _PreparedDraft extends SaleDraft {
  _PreparedDraft(this.method, this.visitId, {this.byQr = false});

  final PaymentMethod method;
  final String? visitId;
  final bool byQr;

  @override
  SaleDraftState build() => SaleDraftState(
    customer: Customer(
      id: 'c-1',
      name: 'Kiosco Norte',
      addresses: const [],
      preferences: const [],
    ),
    visitId: visitId,
    items: const [
      SaleItem(
        product: Product(
          id: 'p-1',
          name: 'Agua 20L',
          unitLabel: 'bidón',
          price: 6500,
        ),
        quantity: 1,
      ),
    ],
    paymentMethod: method,
    chargeTransferByQr: byQr,
  );
}

void main() {
  setUpAll(() async {
    expect(
      await loadRealFonts(),
      isTrue,
      reason: 'Roboto was not found in the Flutter SDK cache',
    );
  });

  late _FakeRegisterSale useCase;
  late _FakeLinks links;
  late ProviderContainer container;

  /// home → "Visita" → "Paso 1" → step 3: a sale with a visit goes back to
  /// "Visita", one without to home.
  Future<void> pumpScreen(
    WidgetTester tester, {
    required PaymentMethod method,
    bool enabled = true,
    bool online = true,
    String? visitId,
    bool byQr = false,
  }) async {
    useCase = _FakeRegisterSale();
    links = _FakeLinks();
    // A fresh tree for every pump, also within one test.
    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Widget page(String title, Widget? next) => Scaffold(
      body: Builder(
        builder: (context) => Column(
          children: [
            Text(title),
            if (next != null)
              TextButton(
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute<void>(builder: (_) => next)),
                child: Text('ir desde $title'),
              ),
          ],
        ),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          saleDraftProvider.overrideWith(
            () => _PreparedDraft(method, visitId, byQr: byQr),
          ),
          registerSaleUseCaseProvider.overrideWithValue(useCase),
          transferDateEnabledProvider.overrideWithValue(true),
          clockProvider.overrideWithValue(() => DateTime(2026, 12, 16, 10)),
          mercadoPagoLinksEnabledProvider.overrideWithValue(enabled),
          isOnlineProvider.overrideWithValue(() async => online),
          paymentLinksRemoteProvider.overrideWithValue(links),
          paidLinkPaymentRepositoryProvider.overrideWithValue(_FakePaidLinks()),
          transactionRunnerProvider.overrideWithValue(
            <T>(Future<T> Function() action) => action(),
          ),
          paymentLinkPushPendingProvider.overrideWithValue(() async {}),
          customerContainerBalancesProvider.overrideWith(
            (ref, id) => Stream.value(const []),
          ),
          containerTypesProvider.overrideWith(
            (ref) => Stream.value(catalogContainerTypes),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: page(
            'Inicio',
            page('Visita', page('Paso 1', const SaleStep3Screen())),
          ),
        ),
      ),
    );
    container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    for (final from in ['Inicio', 'Visita', 'Paso 1']) {
      await tester.tap(find.text('ir desde $from'));
      await tester.pumpAndSettle();
    }
  }

  final qrSwitch = find.byKey(SaleStep3Screen.chargeTransferByQrKey);
  final dateField = find.byKey(TransferDateField.fieldKey);
  final confirmButton = find.widgetWithText(FilledButton, 'Confirmar');
  SaleDraftState draft() => container.read(saleDraftProvider);

  /// Lets routes and futures finish; the QR screen keeps animating.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> turnOnQr(WidgetTester tester) async {
    await tester.ensureVisible(qrSwitch);
    await tester.tap(qrSwitch);
    await tester.pumpAndSettle();
  }

  Future<void> tapConfirm(WidgetTester tester) async {
    await tester.ensureVisible(confirmButton);
    await tester.tap(confirmButton);
    await settle(tester);
  }

  /// Leaves the QR screen, so its polling stops, and lets toasts go.
  Future<void> closeQr(WidgetTester tester) async {
    await tester.tap(find.text('Cerrar'));
    await settle(tester);
    expect(find.byType(PaymentLinkScreen), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  }

  group('the switch', () {
    testWidgets('shows for Transferencia and Mixto with the flag on and '
        'online, off by default', (tester) async {
      for (final method in [PaymentMethod.transfer, PaymentMethod.mixed]) {
        await pumpScreen(tester, method: method);

        expect(qrSwitch, findsOneWidget, reason: method.name);
        expect(
          find.text('Cobrar la transferencia con QR de Mercado Pago'),
          findsOneWidget,
        );
        expect(tester.widget<SwitchListTile>(qrSwitch).value, isFalse);
        expect(dateField, findsOneWidget, reason: method.name);
      }
    });

    testWidgets('hidden for cash and Fiado', (tester) async {
      for (final method in [PaymentMethod.cash, PaymentMethod.credit]) {
        await pumpScreen(tester, method: method);
        expect(qrSwitch, findsNothing, reason: method.name);
      }
    });

    testWidgets('hidden offline: the transfer is recorded by hand', (
      tester,
    ) async {
      await pumpScreen(tester, method: PaymentMethod.transfer, online: false);

      expect(qrSwitch, findsNothing);
      expect(dateField, findsOneWidget);
    });

    testWidgets('hidden with the flag off', (tester) async {
      await pumpScreen(tester, method: PaymentMethod.transfer, enabled: false);

      expect(qrSwitch, findsNothing);
      expect(dateField, findsOneWidget);
    });

    testWidgets('on hides the transfer date and says what the QR charges; '
        'choosing cash turns it off', (tester) async {
      await pumpScreen(tester, method: PaymentMethod.transfer);
      await turnOnQr(tester);

      expect(draft().chargeTransferByQr, isTrue);
      expect(dateField, findsNothing);
      expect(find.text('Monto recibido'), findsNothing);
      expect(
        find.text('Por QR: ${formatMoney(6500)}. Queda fiado hasta que pague.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Efectivo'));
      await tester.pumpAndSettle();
      expect(draft().chargeTransferByQr, isFalse);
      expect(qrSwitch, findsNothing);

      await tester.tap(find.text('Transferencia'));
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(qrSwitch).value, isFalse);
      expect(dateField, findsOneWidget);
    });
  });

  testWidgets('Transferencia by QR: saved as Fiado without asking, then the '
      'QR opens for the sale', (tester) async {
    await pumpScreen(tester, method: PaymentMethod.transfer);
    await turnOnQr(tester);
    await tapConfirm(tester);

    expect(find.byType(AlertDialog), findsNothing, reason: 'no Fiado prompt');
    final sale = useCase.sales.single;
    expect(sale.paymentMethod, PaymentMethod.credit);
    expect(sale.cashAmount, isNull);
    expect(sale.transferAmount, isNull);
    expect(sale.transferDate, isNull);

    expect(find.byType(SaleStep3Screen), findsNothing);
    final screen = tester.widget<PaymentLinkScreen>(
      find.byType(PaymentLinkScreen),
    );
    expect(screen.request.customerId, 'c-1');
    expect(screen.request.saleId, sale.id);
    expect(screen.request.amount, 6500);
    expect(screen.customerName, 'Kiosco Norte');
    expect(links.createCalls.single, (
      purpose: PaymentLinkPurpose.sale,
      saleUuid: sale.id,
    ));

    await closeQr(tester);
    expect(find.text('Inicio'), findsOneWidget, reason: 'no visit: home');
    expect(useCase.sales, hasLength(1));
  });

  testWidgets('Mixto by QR with cash: a partial cash sale without the '
      'partial prompt; the QR charges the rest', (tester) async {
    await pumpScreen(tester, method: PaymentMethod.mixed, visitId: 'v-1');
    await turnOnQr(tester);
    expect(find.widgetWithText(TextField, 'Transferencia'), findsNothing);
    await tester.enterText(find.widgetWithText(TextField, 'Efectivo'), '2000');
    await tester.pump();
    expect(
      find.text('Por QR: ${formatMoney(4500)}. Queda fiado hasta que pague.'),
      findsOneWidget,
    );

    await tapConfirm(tester);

    expect(find.byType(AlertDialog), findsNothing, reason: 'no partial prompt');
    final sale = useCase.sales.single;
    expect(sale.paymentMethod, PaymentMethod.cash);
    expect(sale.cashAmount, 2000);
    expect(sale.transferAmount, isNull);
    final screen = tester.widget<PaymentLinkScreen>(
      find.byType(PaymentLinkScreen),
    );
    expect(screen.request.saleId, sale.id);
    expect(screen.request.amount, 4500);

    await closeQr(tester);
    expect(find.text('Visita'), findsOneWidget, reason: 'two pops');
  });

  testWidgets('Mixto by QR whose cash covers the sale cannot confirm', (
    tester,
  ) async {
    await pumpScreen(tester, method: PaymentMethod.mixed);
    await turnOnQr(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Efectivo'), '6500');
    await tester.pump();

    expect(
      find.text('El efectivo cubre la venta: no queda nada para el QR.'),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(confirmButton).onPressed, isNull);
  });

  testWidgets('a QR chosen before the step went offline is turned off: '
      'the transfer is recorded by hand', (tester) async {
    await pumpScreen(
      tester,
      method: PaymentMethod.transfer,
      online: false,
      byQr: true,
    );

    expect(draft().chargeTransferByQr, isFalse);
    expect(dateField, findsOneWidget);
    await tapConfirm(tester);
    await tester.pump(const Duration(seconds: 5));

    expect(useCase.sales.single.paymentMethod, PaymentMethod.transfer);
    expect(find.byType(PaymentLinkScreen), findsNothing);
  });

  testWidgets('switch off: a transfer is recorded by hand and no QR opens', (
    tester,
  ) async {
    await pumpScreen(tester, method: PaymentMethod.transfer);
    await tapConfirm(tester);
    await tester.pump(const Duration(seconds: 5));

    final sale = useCase.sales.single;
    expect(sale.paymentMethod, PaymentMethod.transfer);
    expect(sale.transferDate, DateTime(2026, 12, 16));
    expect(find.byType(PaymentLinkScreen), findsNothing);
    expect(links.createCalls, isEmpty);
  });
}
