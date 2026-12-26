import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/domain/usecases/cancel_payment.usecase.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/payments/presentation/widgets/payment_operation_tile.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/presentation/providers/sale_repository_provider.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/presentation/providers/pending_change_repository_provider.dart';
import 'package:app/features/visits/domain/models/visit_summary.dart';
import 'package:app/features/visits/presentation/providers/visit_repository_provider.dart';
import 'package:app/features/visits/presentation/screens/visit_screen.dart';

import '../../../support/container_types.dart';
import '../../../support/real_fonts.dart';
import 'no_history_download.dart';

/// S7: the payments of one collection show as one card in the REGISTRO.
final _now = DateTime(2026, 12, 26, 12);
final _customer = Customer(
  id: 'c-1',
  name: 'Tolaba',
  addresses: const [],
  preferences: const [],
);

final _stop = RouteStop(
  id: 's-1',
  customer: _customer,
  status: StopStatus.done,
  scheduledAt: DateTime(2026, 12, 26, 9),
  visit: VisitSummary(
    visitId: 'v-1',
    arrivedAt: DateTime(2026, 12, 26, 10),
    saleMethods: const [PaymentMethod.cash],
    salesTotal: 6500,
  ),
);

final _sale = Sale(
  id: 'sale-1',
  customer: _customer,
  items: const [
    SaleItem(
      product: Product(id: 'p-1', name: 'Agua 20L', unitLabel: '', price: 3250),
      quantity: 2,
    ),
  ],
  total: 6500,
  paymentMethod: PaymentMethod.cash,
  date: DateTime(2026, 12, 26, 10),
  visitId: 's-1',
);

Payment _payment(
  String id, {
  String? saleId,
  String? operationId,
  int amount = 6500,
  PaymentType type = PaymentType.cash,
  Duration after = Duration.zero,
  bool cancelled = false,
}) => Payment(
  id: id,
  customerId: 'c-1',
  amount: amount,
  type: type,
  createdAt: DateTime(2026, 12, 26, 10).add(after),
  visitId: 's-1',
  saleId: saleId,
  operationId: operationId,
  isCancelled: cancelled,
);

/// \$13.000 collected at once: \$6.500 for the sale and \$6.500 of debt.
final _collection = [
  _payment('pay-sale', saleId: 'sale-1', operationId: 'op-1'),
  _payment(
    'pay-debt',
    operationId: 'op-1',
    after: const Duration(milliseconds: 20),
  ),
];

class _FakeCancelPayment implements CancelPaymentUseCase {
  final calls = <(String, String?)>[];

  @override
  Future<void> execute(String paymentId, {String? reason}) async {
    calls.add((paymentId, reason));
  }

  @override
  Future<bool> applyServerCancellation(
    String paymentId, {
    required DateTime at,
    String? reason,
  }) => throw UnimplementedError();
}

void main() {
  late _FakeCancelPayment cancelPayment;

  Future<void> pumpVisit(
    WidgetTester tester, {
    required List<Payment> payments,
    List<Sale>? sales,
    List<PendingChange> pending = const [],
  }) async {
    tester.view.physicalSize = const Size(400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    cancelPayment = _FakeCancelPayment();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          noHistoryDownload,
          clockProvider.overrideWithValue(() => _now),
          routeStopByIdProvider('s-1').overrideWith((ref) => _stop),
          cancelPaymentUseCaseProvider.overrideWithValue(cancelPayment),
          customerBalanceProvider('c-1').overrideWith((_) => Stream.value(0)),
          stopSalesProvider(
            's-1',
          ).overrideWith((ref) => Stream.value(sales ?? [_sale])),
          visitPaymentsProvider(
            's-1',
          ).overrideWith((ref) => Stream.value(payments)),
          visitMovementsProvider('s-1').overrideWith((_) async => const []),
          customerContainerBalancesProvider(
            'c-1',
          ).overrideWith((_) => Stream.value([])),
          containerTypesProvider.overrideWith(
            (_) => Stream.value(catalogContainerTypes),
          ),
          visitOutcomesProvider.overrideWith((_) => Stream.value(const [])),
          recordSyncStatusProvider.overrideWith(
            (ref, key) => Stream.value(
              pending
                  .where((c) => c.entity == key.entity && c.entityId == key.id)
                  .firstOrNull,
            ),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData(extensions: [MarilinTokens.light]),
          home: const VisitScreen(stopId: 's-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder inCard(Finder finder) =>
      find.descendant(of: find.byType(PaymentOperationTile), matching: finder);

  PendingChange change(String id, PendingStatus status) => PendingChange(
    id: id.hashCode,
    entity: PendingEntity.payment,
    entityId: id,
    action: PendingAction.insert,
    status: status,
    createdAt: _now,
  );

  testWidgets('one \$13.000 collection of \$6.500 Venta and \$6.500 Deuda '
      'anterior in cash is one card with both concepts and the total', (
    tester,
  ) async {
    await pumpVisit(tester, payments: _collection);

    expect(find.byType(PaymentOperationTile), findsOneWidget);
    expect(find.text('Cobro de la venta'), findsNothing);
    expect(find.text('Cobro registrado'), findsNothing);
    expect(inCard(find.text('Venta')), findsOneWidget);
    expect(inCard(find.text('Deuda anterior')), findsOneWidget);
    expect(inCard(find.text('EFECTIVO')), findsNWidgets(2));
    expect(inCard(find.text('\$6.500')), findsNWidgets(2));
    expect(inCard(find.text('Total')), findsOneWidget);
    expect(inCard(find.text('\$13.000')), findsOneWidget);
    // Only the debt part can be cancelled from the card.
    expect(inCard(find.text('Anular cobro')), findsOneWidget);
  });

  testWidgets('cancelling the card cancels the debt part, never the sale '
      'part', (tester) async {
    await pumpVisit(tester, payments: _collection);

    await tester.tap(inCard(find.text('Anular cobro')));
    await tester.pumpAndSettle();
    expect(find.text('¿Anular el cobro?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Anular'));
    await tester.pumpAndSettle();

    expect(cancelPayment.calls, [('pay-debt', null)]);
  });

  testWidgets('a card whose debt part is already cancelled offers no '
      'cancellation and keeps the sale for "Anular venta"', (tester) async {
    await pumpVisit(
      tester,
      payments: [
        _collection.first,
        _payment(
          'pay-debt',
          operationId: 'op-1',
          after: const Duration(milliseconds: 20),
          cancelled: true,
        ),
      ],
    );

    expect(inCard(find.text('Anular cobro')), findsNothing);
    expect(find.text('Anular venta'), findsOneWidget);
    expect(inCard(find.text('\$6.500')), findsNWidgets(3));
  });

  testWidgets('one unsent part makes the card show one "Sin enviar"', (
    tester,
  ) async {
    // Real glyphs: the badge and the cancel action share one line.
    expect(
      await loadRealFonts(),
      isTrue,
      reason: 'Roboto was not found in the Flutter SDK cache',
    );
    await pumpVisit(
      tester,
      payments: _collection,
      pending: [
        change('pay-sale', PendingStatus.sent),
        change('pay-debt', PendingStatus.pending),
      ],
    );

    expect(inCard(find.text('Sin enviar')), findsOneWidget);
  });

  testWidgets('a card whose parts were all sent shows no sync badge', (
    tester,
  ) async {
    await pumpVisit(
      tester,
      payments: _collection,
      pending: [
        change('pay-sale', PendingStatus.sent),
        change('pay-debt', PendingStatus.sent),
      ],
    );

    expect(inCard(find.text('Sin enviar')), findsNothing);
  });

  testWidgets('a payment of its own still shows as before', (tester) async {
    await pumpVisit(
      tester,
      sales: const [],
      payments: [_payment('pay-old', amount: 500)],
    );

    expect(find.byType(PaymentOperationTile), findsNothing);
    expect(find.text('Cobro registrado'), findsOneWidget);
    expect(find.text('Anular cobro'), findsOneWidget);
  });
}
