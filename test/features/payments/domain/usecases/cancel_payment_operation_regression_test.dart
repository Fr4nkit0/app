// Regression tests for field test 8, S7 (operation cancel): atomicity,
// sale parts, already-cancelled and other-day siblings, server cancellations
// and the unchanged push payload.
import 'dart:convert';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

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

/// Fails on the [failOn]-th cancelPayment call, after delegating the earlier ones.
class _FailingRepo extends DriftPaymentRepository {
  _FailingRepo(super.db, this.failOn);
  final int failOn;
  int calls = 0;
  @override
  Future<void> cancelPayment(
    Payment payment, {
    required DateTime at,
    String? reason,
    bool queue = true,
  }) async {
    calls++;
    if (calls == failOn) throw StateError('boom');
    await super.cancelPayment(payment, at: at, reason: reason, queue: queue);
  }
}

void main() {
  late AppDatabase db;
  late DriftPaymentRepository payments;
  final customer = Customer(
    id: 'c-1',
    name: 'T',
    addresses: const [],
    preferences: const [],
  );
  const product = Product(id: 'p-1', name: 'B', unitLabel: 'B', price: 3250);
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

  Future<String> snapshot() async {
    final p = await (db.select(
      db.paymentTable,
    )..orderBy([(t) => drift.OrderingTerm.asc(t.paymentId)])).get();
    final e = await db.select(db.customerAccountEntryTable).get();
    final q = await db.select(db.pendingChangeTable).get();
    final b = await db.select(db.customerBalanceTable).get();
    return jsonEncode([
      [
        for (final r in p)
          [r.paymentId, r.status, r.cancelledAt?.toIso8601String()],
      ],
      e.length,
      q.length,
      [for (final r in b) r.currentBalance],
    ]);
  }

  Sale sale(
    PaymentMethod m, {
    int? cash,
    int? transfer,
    String id = 'sale-1',
    String? visit = 's-1',
  }) => Sale(
    id: id,
    customer: customer,
    items: const [SaleItem(product: product, quantity: 2)],
    total: 6500,
    paymentMethod: m,
    date: at,
    cashAmount: cash,
    transferAmount: transfer,
    visitId: visit,
  );

  RegisterSaleUseCase reg() => RegisterSaleUseCase(
    saleRepo: DriftSaleRepository(db),
    paymentRepo: payments,
    inventoryRepo: DriftInventoryRepository(db),
    transaction: driftTransactionRunner(db),
  );

  test('atomic: failure on second part rolls back first (S7 cancel)', () async {
    await reg().execute(
      sale(PaymentMethod.mixed, cash: 8000, transfer: 5000),
      debtAmount: 6500,
    );
    final debt = [
      for (final r in await db.select(db.paymentTable).get())
        if (r.saleId == null) r.paymentId,
    ];
    expect(debt, hasLength(2));
    final before = await snapshot();
    final repo = _FailingRepo(db, 2);
    final uc = CancelPaymentUseCase(
      paymentRepo: repo,
      transaction: driftTransactionRunner(db),
      now: () => at,
    );
    await expectLater(uc.execute(debt.first), throwsA(anything));
    expect(repo.calls, 2);
    expect(await snapshot(), before);
  });

  test(
    'sale part still rejected with the same error; nothing changes',
    () async {
      await reg().execute(sale(PaymentMethod.cash), debtAmount: 6500);
      final salePart = (await db.select(db.paymentTable).get()).firstWhere(
        (r) => r.saleId != null,
      );
      final before = await snapshot();
      final uc = CancelPaymentUseCase(
        paymentRepo: payments,
        transaction: driftTransactionRunner(db),
        now: () => at,
      );
      await expectLater(
        uc.execute(salePart.paymentId),
        throwsA(
          predicate(
            (e) => e.toString().contains(
              'Este cobro se anula junto con su venta.',
            ),
          ),
        ),
      );
      expect(await snapshot(), before);
    },
  );

  test(
    'already-cancelled sibling not re-cancelled (one queue row each)',
    () async {
      var n = 0;
      final rd = RegisterDebtPaymentUseCase(
        paymentRepo: payments,
        transaction: driftTransactionRunner(db),
        now: () => at,
        newId: () => 'pay-${n++}',
        newOperationId: () => 'op-x',
      );
      await rd.execute(
        customerId: customer.id,
        split: const PaymentSplit(cash: 600, transfer: 400),
        visitId: 's-1',
      );
      // Cancel pay-1 alone via repo (e.g. earlier partial cancellation by server), then the group.
      await payments.cancelPayment(
        (await payments.findPayment('pay-1'))!,
        at: at,
        queue: false,
      );
      final uc = CancelPaymentUseCase(
        paymentRepo: payments,
        transaction: driftTransactionRunner(db),
        now: () => at,
      );
      await uc.execute('pay-0');
      final q = [
        for (final c in await db.select(db.pendingChangeTable).get())
          if (c.entity == 'payment_cancellation') c.entityId,
      ];
      expect(q, ['pay-0']);
      final entries = await db.select(db.customerAccountEntryTable).get();
      expect(entries.where((e) => e.entryType == 'ADJUSTMENT').length, 2);
    },
  );

  test('sibling from another day (same op id) not cancelled', () async {
    for (final (id, day) in [
      ('a', at),
      ('b', at.subtract(const Duration(days: 1))),
    ]) {
      await payments.recordPayment(
        Payment(
          id: id,
          customerId: customer.id,
          amount: 100,
          type: PaymentType.cash,
          createdAt: day,
          operationId: 'op-1',
        ),
      );
    }
    final uc = CancelPaymentUseCase(
      paymentRepo: payments,
      transaction: driftTransactionRunner(db),
      now: () => at,
    );
    await uc.execute('a');
    final st = {
      for (final r in await db.select(db.paymentTable).get())
        r.paymentId: r.status,
    };
    expect(st, {'a': 'CANCELLED', 'b': 'CONFIRMED'});
  });

  test(
    'mixed sale without debt: settling payments get no operation id',
    () async {
      await reg().execute(
        sale(PaymentMethod.mixed, cash: 3000, transfer: 3500),
      );
      final rows = await db.select(db.paymentTable).get();
      expect(rows, hasLength(2));
      expect(rows.map((r) => r.operationId), everyElement(isNull));
    },
  );

  test(
    'applyServerCancellation of a grouped payment cancels only it',
    () async {
      var n = 0;
      final rd = RegisterDebtPaymentUseCase(
        paymentRepo: payments,
        transaction: driftTransactionRunner(db),
        now: () => at,
        newId: () => 'pay-${n++}',
        newOperationId: () => 'op-y',
      );
      await rd.execute(
        customerId: customer.id,
        split: const PaymentSplit(cash: 600, transfer: 400),
      );
      final uc = CancelPaymentUseCase(
        paymentRepo: payments,
        transaction: driftTransactionRunner(db),
        now: () => at,
      );
      expect(await uc.applyServerCancellation('pay-0', at: at), isTrue);
      final st = {
        for (final r in await db.select(db.paymentTable).get())
          r.paymentId: r.status,
      };
      expect(st, {'pay-0': 'CANCELLED', 'pay-1': 'CONFIRMED'});
    },
  );

  test('queued payment payload keys', () async {
    await reg().execute(sale(PaymentMethod.cash), debtAmount: 6500);
    final q = await db.select(db.pendingChangeTable).get();
    final queued = q.where((c) => c.entity == 'payment').toList();
    expect(queued, isNotEmpty);
    for (final c in queued) {
      final keys = (jsonDecode(c.payload!) as Map).keys;
      expect(keys, isNot(contains('operationId')));
      expect(keys, contains('transactionUuid'));
    }
  });
}
