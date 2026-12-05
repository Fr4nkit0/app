import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/payments/domain/models/sale_debt_allocation.dart';
import 'package:app/features/payments/domain/transfer_date.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';

/// S1 (#15): the day a transfer was made or notified, apart from the day the
/// payment is registered.
void main() {
  final paidAt = DateTime(2026, 12, 4, 18, 45);

  group('TransferDate', () {
    test('dayOf keeps only the date', () {
      expect(TransferDate.dayOf(paidAt), DateTime(2026, 12, 4));
    });

    test('the latest day is the payment day and the earliest 30 days '
        'before it', () {
      expect(TransferDate.latestFor(paidAt), DateTime(2026, 12, 4));
      expect(TransferDate.earliestFor(paidAt), DateTime(2026, 11, 4));
    });

    test('a day from 30 days before the payment up to its day is valid', () {
      expect(TransferDate.problem(DateTime(2026, 12, 4), paidAt: paidAt), null);
      expect(TransferDate.problem(DateTime(2026, 12, 2), paidAt: paidAt), null);
      expect(TransferDate.problem(DateTime(2026, 11, 4), paidAt: paidAt), null);
    });

    test('a day after the payment is rejected', () {
      expect(
        TransferDate.problem(DateTime(2026, 12, 5), paidAt: paidAt),
        'La fecha de la transferencia no puede ser posterior al pago.',
      );
    });

    test('a day more than 30 days before the payment is rejected', () {
      expect(
        TransferDate.problem(DateTime(2026, 11, 3), paidAt: paidAt),
        'La fecha de la transferencia no puede ser de más de 30 días antes '
        'del pago.',
      );
    });

    test('travels as YYYY-MM-DD and is read back as that day', () {
      expect(TransferDate.toWire(DateTime(2026, 2, 3, 23, 59)), '2026-02-03');
      expect(TransferDate.fromWire('2026-12-02'), DateTime(2026, 12, 2));
      expect(TransferDate.fromWire(null), null);
      expect(TransferDate.fromWire(''), null);
      expect(TransferDate.fromWire('not a date'), null);
    });

    test('"Transferido el 02/12" only when it differs from the day the '
        'payment was registered', () {
      expect(
        TransferDate.transferredOnLabel(
          DateTime(2026, 12, 2),
          registeredAt: paidAt,
        ),
        'Transferido el 02/12',
      );
      expect(
        TransferDate.transferredOnLabel(
          DateTime(2026, 12, 4),
          registeredAt: paidAt,
        ),
        null,
      );
      expect(TransferDate.transferredOnLabel(null, registeredAt: paidAt), null);
    });
  });

  group('payments carry the transfer date on the transfer part only', () {
    test('a mixed split dates its transfer payment, never its cash one', () {
      final payments = PaymentSplit(
        cash: 600,
        transfer: 400,
        transferDate: DateTime(2026, 12, 2, 10, 30),
      ).toPayments(customerId: 'c1', at: paidAt, idFor: (i) => 'p$i');

      expect(payments.map((p) => (p.type, p.transferDate)), [
        (PaymentType.cash, null),
        (PaymentType.transfer, DateTime(2026, 12, 2)),
      ]);
    });

    test('a split without a transfer date leaves it null', () {
      final payments = const PaymentSplit(
        transfer: 400,
      ).toPayments(customerId: 'c1', at: paidAt, idFor: (i) => 'p$i');

      expect(payments.single.transferDate, null);
    });

    test('splits with different transfer dates are different', () {
      expect(
        PaymentSplit(transfer: 400, transferDate: DateTime(2026, 12, 2)),
        isNot(const PaymentSplit(transfer: 400)),
      );
      expect(
        PaymentSplit(transfer: 400, transferDate: DateTime(2026, 12, 2)),
        PaymentSplit(transfer: 400, transferDate: DateTime(2026, 12, 2)),
      );
    });

    test('a sale paid with debt dates the transfer of both parts', () {
      final allocation = SaleDebtAllocation.of(
        PaymentSplit(
          cash: 500,
          transfer: 1500,
          transferDate: DateTime(2026, 12, 2),
        ),
        saleTotal: 1000,
        debtAmount: 1000,
      );
      final payments = allocation.toPayments(
        customerId: 'c1',
        at: paidAt,
        saleId: 's1',
        saleIdFor: (i) => 'sp$i',
        debtIdFor: (i) => 'dp$i',
        transactionUuidFor: (type) => 'tx-${type.dbValue}',
      );

      expect(
        [
          for (final p in [...payments.sale, ...payments.debt])
            (p.type, p.amount, p.transferDate),
        ],
        [
          (PaymentType.cash, 500, null),
          (PaymentType.transfer, 500, DateTime(2026, 12, 2)),
          (PaymentType.transfer, 1000, DateTime(2026, 12, 2)),
        ],
      );
    });

    test('a sale settles with its transfer date', () {
      final sale = Sale(
        id: 's1',
        customer: Customer(
          id: 'c1',
          name: 'Ana',
          addresses: const [],
          preferences: const [],
        ),
        items: const [
          SaleItem(
            product: Product(id: 'p1', name: 'Agua', unitLabel: '', price: 10),
            quantity: 1,
          ),
        ],
        total: 10,
        paymentMethod: PaymentMethod.mixed,
        date: paidAt,
        cashAmount: 4,
        transferAmount: 6,
        transferDate: DateTime(2026, 12, 2),
      );

      expect(
        sale.settlement,
        PaymentSplit(cash: 4, transfer: 6, transferDate: DateTime(2026, 12, 2)),
      );
    });
  });
}
