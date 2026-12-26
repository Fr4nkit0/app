import 'dart:convert';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/payments/domain/usecases/cancel_payment.usecase.dart';
import 'package:app/features/payments/domain/usecases/register_debt_payment.usecase.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/sales/data/repositories/drift.sale.repository.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';

/// S7: the payments of one collection share an operation id, stored on
/// the device only.
void main() {
  late AppDatabase db;
  late DriftPaymentRepository payments;

  final customer = Customer(
    id: 'c-1',
    name: 'Tolaba',
    addresses: const [],
    preferences: const [],
  );
  const product = Product(
    id: 'p-1',
    name: 'Bidón 20L',
    unitLabel: 'Bidón',
    price: 3250,
  );
  final at = DateTime(2026, 12, 26, 10);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    payments = DriftPaymentRepository(db);
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: drift.Value(customer.id),
            name: customer.name,
          ),
        );
    await db
        .into(db.customerBalanceTable)
        .insert(
          CustomerBalanceTableCompanion.insert(
            customerId: customer.id,
            currentBalance: const drift.Value(13000),
          ),
        );
  });
  tearDown(() => db.close());

  Future<List<PaymentTableData>> rows() => (db.select(
    db.paymentTable,
  )..orderBy([(t) => drift.OrderingTerm.asc(t.createdAt)])).get();

  Future<List<Map<String, dynamic>>> queuedPayments() async => [
    for (final c in await db.select(db.pendingChangeTable).get())
      if (c.entity == 'payment') jsonDecode(c.payload!) as Map<String, dynamic>,
  ];

  RegisterSaleUseCase registerSale() => RegisterSaleUseCase(
    saleRepo: DriftSaleRepository(db),
    paymentRepo: payments,
    inventoryRepo: DriftInventoryRepository(db),
    transaction: driftTransactionRunner(db),
  );

  Sale sale(PaymentMethod method, {int? cash, int? transfer}) => Sale(
    id: 'sale-1',
    customer: customer,
    items: const [SaleItem(product: product, quantity: 2)],
    total: 6500,
    paymentMethod: method,
    date: at,
    cashAmount: cash,
    transferAmount: transfer,
    visitId: 's-1',
  );

  final saleOperationId = const Uuid().v5(
    Namespace.url.value,
    'sale-operation/sale-1',
  );

  group('RegisterSaleUseCase', () {
    test('a \$6.500 sale plus \$6.500 of debt in cash stores one operation '
        'id on both payments, without changing what is pushed', () async {
      await registerSale().execute(sale(PaymentMethod.cash), debtAmount: 6500);

      final stored = await rows();
      expect(
        [for (final r in stored) (r.saleId, r.amount, r.operationId)],
        [('sale-1', 6500, saleOperationId), (null, 6500, saleOperationId)],
      );
      final loaded = await payments.getVisitPayments('s-1');
      expect({for (final p in loaded) p.operationId}, {saleOperationId});
      final queued = await queuedPayments();
      expect(queued, hasLength(2));
      for (final payload in queued) {
        expect(payload.containsKey('operationId'), isFalse);
        expect(payload.values, isNot(contains(saleOperationId)));
      }
      // The per-method transaction uuid stays as it was.
      expect({for (final p in queued) p['transactionUuid']}, hasLength(1));
    });

    test('a mixed sale plus debt shares one operation id across methods and '
        'parts', () async {
      await registerSale().execute(
        sale(PaymentMethod.mixed, cash: 5000, transfer: 8000),
        debtAmount: 6500,
      );

      final stored = await rows();
      expect(stored, hasLength(3));
      expect({for (final r in stored) r.operationId}, {saleOperationId});
      final queued = await queuedPayments();
      expect(
        {for (final p in queued) p['transactionUuid']},
        hasLength(2),
        reason: 'one transaction uuid per method, as before',
      );
    });
  });

  group('RegisterDebtPaymentUseCase', () {
    RegisterDebtPaymentUseCase registerDebt() {
      var next = 0;
      var nextOperation = 0;
      return RegisterDebtPaymentUseCase(
        paymentRepo: payments,
        transaction: driftTransactionRunner(db),
        now: () => at,
        newId: () => 'pay-${next++}',
        newOperationId: () => 'op-${nextOperation++}',
      );
    }

    test(
      'the two rows of a mixed payment share a fresh operation id',
      () async {
        await registerDebt().execute(
          customerId: customer.id,
          split: const PaymentSplit(cash: 600, transfer: 400),
          visitId: 's-1',
        );

        expect(
          [for (final r in await rows()) (r.paymentId, r.operationId)],
          [('pay-0', 'op-0'), ('pay-1', 'op-0')],
        );
        for (final payload in await queuedPayments()) {
          expect(payload.containsKey('operationId'), isFalse);
        }
      },
    );

    test('each payment gets its own operation id', () async {
      final useCase = registerDebt();
      await useCase.execute(
        customerId: customer.id,
        split: const PaymentSplit(cash: 400),
      );
      await useCase.execute(
        customerId: customer.id,
        split: const PaymentSplit(cash: 300),
      );

      expect([for (final r in await rows()) r.operationId], ['op-0', 'op-1']);
    });
  });

  group('CancelPaymentUseCase', () {
    CancelPaymentUseCase cancel() => CancelPaymentUseCase(
      paymentRepo: payments,
      transaction: driftTransactionRunner(db),
      now: () => at.add(const Duration(hours: 1)),
    );

    Future<int> balance() => payments.watchCustomerBalance(customer.id).first;

    test('cancelling a debt part cancels every debt part of its operation in '
        'one go and leaves the sale parts to the sale', () async {
      await registerSale().execute(
        sale(PaymentMethod.mixed, cash: 8000, transfer: 5000),
        debtAmount: 6500,
      );
      final debtParts = [
        for (final r in await rows())
          if (r.saleId == null) r.paymentId,
      ];
      expect(debtParts, hasLength(2));
      final before = await balance();

      await cancel().execute(debtParts.first, reason: 'Error');

      final stored = await rows();
      expect(
        [for (final r in stored) (r.saleId, r.status)],
        [('sale-1', 'CONFIRMED'), (null, 'CANCELLED'), (null, 'CANCELLED')],
      );
      expect(await balance(), before + 6500);
      final cancellations = [
        for (final c in await db.select(db.pendingChangeTable).get())
          if (c.entity == 'payment_cancellation') c.entityId,
      ];
      expect(cancellations.toSet(), debtParts.toSet());
    });

    test(
      'a payment without an operation id still cancels only itself',
      () async {
        for (final id in ['old-1', 'old-2']) {
          await payments.recordPayment(
            Payment(
              id: id,
              customerId: customer.id,
              amount: 500,
              type: PaymentType.cash,
              createdAt: at,
              visitId: 's-1',
            ),
          );
        }

        await cancel().execute('old-1');

        expect(
          [for (final r in await rows()) (r.paymentId, r.status)],
          [('old-1', 'CANCELLED'), ('old-2', 'CONFIRMED')],
        );
      },
    );
  });
}
