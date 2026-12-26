import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/domain/payment_operation.dart';

void main() {
  final at = DateTime(2026, 12, 26, 10);

  Payment payment(
    String id, {
    String? operationId,
    String? saleId,
    int amount = 6500,
    PaymentType type = PaymentType.cash,
    Duration after = Duration.zero,
    bool cancelled = false,
  }) => Payment(
    id: id,
    customerId: 'c-1',
    amount: amount,
    type: type,
    createdAt: at.add(after),
    visitId: 's-1',
    saleId: saleId,
    operationId: operationId,
    isCancelled: cancelled,
  );

  test('a sale part and a debt part of one collection are one operation with '
      'two concepts and the consolidated total (S7)', () {
    final operations = groupPaymentOperations([
      payment(
        'debt',
        operationId: 'op-1',
        after: const Duration(milliseconds: 20),
      ),
      payment('sale', operationId: 'op-1', saleId: 'sale-1'),
    ]);

    expect(operations, hasLength(1));
    final operation = operations.single;
    expect(operation.id, 'op-1');
    expect(operation.isGrouped, isTrue);
    expect([for (final p in operation.payments) p.id], ['sale', 'debt']);
    expect(
      [
        for (final c in operation.concepts)
          (c.kind, c.label, c.type, c.amount, c.isCancelled),
      ],
      [
        (PaymentConceptKind.sale, 'Venta', PaymentType.cash, 6500, false),
        (
          PaymentConceptKind.previousDebt,
          'Deuda anterior',
          PaymentType.cash,
          6500,
          false,
        ),
      ],
    );
    expect(operation.total, 13000);
    expect(operation.isCancelled, isFalse);
  });

  test('payments without an operation id are operations of their own, '
      'ordered by their first payment', () {
    final operations = groupPaymentOperations([
      payment('late', after: const Duration(hours: 1)),
      payment(
        'mixed-transfer',
        operationId: 'op-2',
        type: PaymentType.transfer,
        after: const Duration(minutes: 1, milliseconds: 10),
      ),
      payment('old', amount: 500),
      payment(
        'mixed-cash',
        operationId: 'op-2',
        after: const Duration(minutes: 1),
      ),
    ]);

    expect([for (final o in operations) o.id], ['old', 'op-2', 'late']);
    expect([for (final o in operations) o.isGrouped], [false, true, false]);
    expect(operations.first.total, 500);
    expect(
      [for (final c in operations[1].concepts) (c.label, c.type)],
      [
        ('Deuda anterior', PaymentType.cash),
        ('Deuda anterior', PaymentType.transfer),
      ],
    );
  });

  test('a cancelled part no longer counts in the total; a fully cancelled '
      'operation keeps its whole total and is cancelled', () {
    final partly = groupPaymentOperations([
      payment('sale', operationId: 'op-1', saleId: 'sale-1'),
      payment(
        'debt',
        operationId: 'op-1',
        after: const Duration(milliseconds: 20),
        cancelled: true,
      ),
    ]).single;
    expect(partly.total, 6500);
    expect(partly.isCancelled, isFalse);
    expect([for (final c in partly.concepts) c.isCancelled], [false, true]);

    final whole = groupPaymentOperations([
      payment('a', operationId: 'op-3', cancelled: true),
      payment('b', operationId: 'op-3', amount: 1000, cancelled: true),
    ]).single;
    expect(whole.total, 7500);
    expect(whole.isCancelled, isTrue);
  });

  test('only the debt parts of today that still count are cancellable', () {
    final now = at.add(const Duration(hours: 2));
    final operation = groupPaymentOperations([
      payment('sale', operationId: 'op-1', saleId: 'sale-1'),
      payment('debt-cash', operationId: 'op-1'),
      payment('debt-transfer', operationId: 'op-1', cancelled: true),
    ]).single;

    expect(
      [for (final p in operation.cancellablePaymentsOn(now)) p.id],
      ['debt-cash'],
    );
    expect(
      operation.cancellablePaymentsOn(now.add(const Duration(days: 1))),
      isEmpty,
    );
  });
}
