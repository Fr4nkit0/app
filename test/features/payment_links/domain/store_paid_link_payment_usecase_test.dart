import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/payment_links/data/repositories/paid_link_payment_repository.dart';
import 'package:app/features/payment_links/domain/models/payment_link.dart';
import 'package:app/features/payment_links/domain/payment_link_charge.dart';
import 'package:app/features/payment_links/domain/usecases/store_paid_link_payment.usecase.dart';
import 'package:app/features/payments/data/repositories/customer_account.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/sales/data/database/record_status.dart';

/// S1, S7: a paid link's transfer is stored once, as a TRANSFER payment
/// the server already holds.
void main() {
  late AppDatabase db;
  late StorePaidLinkPaymentUseCase sut;
  final paidAt = DateTime.utc(2026, 12, 16, 13, 5);

  final payment = PaidLinkPayment(
    serverId: 901,
    amount: 5400,
    paidAt: paidAt,
    transferDate: DateTime(2026, 12, 16),
    customerBalance: 4600,
  );

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    var next = 0;
    sut = StorePaidLinkPaymentUseCase(
      repository: DriftPaidLinkPaymentRepository(db),
      transaction: driftTransactionRunner(db),
      newId: () => 'pay-${next++}',
    );
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const Value('c-1'),
            name: 'Kiosco Norte',
            serverId: const Value(29),
          ),
        );
    await CustomerAccount(db).post('c-1', 10000);
  });
  tearDown(() => db.close());

  const sale = PaymentLinkRequest.sale(customerId: 'c-1', saleId: 'sale-1');
  const balance = PaymentLinkRequest.balance(customerId: 'c-1', amount: 5400);

  test('stores a TRANSFER payment with its server id, sale and transfer '
      'date', () async {
    await sut.execute(sale, payment);

    final row = await db.select(db.paymentTable).getSingle();
    expect(row.paymentId, 'pay-0');
    expect(row.customerId, 'c-1');
    expect(row.amount, 5400);
    expect(row.paymentMethod, PaymentType.transfer.dbValue);
    expect(row.serverId, 901);
    expect(row.saleId, 'sale-1');
    expect(row.transferDate, DateTime(2026, 12, 16));
    expect(row.createdAt, paidAt.toLocal());
    expect(row.status, RecordStatus.confirmed);
  });

  test('a balance payment has no sale', () async {
    await sut.execute(balance, payment);

    final row = await db.select(db.paymentTable).getSingle();
    expect(row.saleId, isNull);
    expect(row.serverId, 901);
  });

  test('books its PAYMENT ledger entry and takes the balance the server '
      'reports', () async {
    await sut.execute(balance, payment);

    final entry = await db.select(db.customerAccountEntryTable).getSingle();
    expect(entry.customerId, 'c-1');
    expect(entry.paymentId, 'pay-0');
    expect(entry.entryType, 'PAYMENT');
    expect(entry.amount, 5400);
    expect(entry.direction, -1);
    expect(entry.createdAt, paidAt.toLocal());

    final account = await db.select(db.customerBalanceTable).getSingle();
    expect(account.currentBalance, 4600);
  });

  test('a download that already counted the payment is not subtracted '
      'again', () async {
    // The pull ran between Mercado Pago approving and the app looking.
    await CustomerAccount(db).reconcile('c-1', 4600);

    await sut.execute(balance, payment);

    expect(await CustomerAccount(db).balanceOf('c-1'), 4600);
  });

  test(
    'the server balance keeps what is still pending on the device',
    () async {
      await DriftPaymentRepository(db).recordPayment(
        Payment(
          id: 'cash-1',
          customerId: 'c-1',
          amount: 1000,
          type: PaymentType.cash,
          createdAt: DateTime(2026, 12, 16, 9),
        ),
      );

      await sut.execute(balance, payment);

      // 4600 on the server, minus the cash payment it has not received.
      expect(await CustomerAccount(db).balanceOf('c-1'), 3600);
    },
  );

  test('without the server balance the local one is left for the next '
      'download', () async {
    await sut.execute(
      balance,
      PaidLinkPayment(serverId: 902, amount: 5400, paidAt: paidAt),
    );

    expect(await db.select(db.paymentTable).get(), hasLength(1));
    expect(await db.select(db.customerAccountEntryTable).get(), hasLength(1));
    expect(await CustomerAccount(db).balanceOf('c-1'), 10000);
  });

  test('queues nothing for push, so the balance is not lowered again on '
      'reconcile', () async {
    await sut.execute(sale, payment);

    expect(await db.select(db.pendingChangeTable).get(), isEmpty);
    expect(await CustomerAccount(db).pendingDelta('c-1'), 0);
  });

  test('storing the same server id twice changes nothing', () async {
    await sut.execute(sale, payment);
    await sut.execute(sale, payment);

    expect(await db.select(db.paymentTable).get(), hasLength(1));
    expect(await db.select(db.customerAccountEntryTable).get(), hasLength(1));
    expect(await CustomerAccount(db).balanceOf('c-1'), 4600);
    expect(await db.select(db.pendingChangeTable).get(), isEmpty);
  });

  test('a payment the bootstrap already stored is left alone', () async {
    await db
        .into(db.paymentTable)
        .insert(
          PaymentTableCompanion.insert(
            paymentId: const Value('from-bootstrap'),
            customerId: 'c-1',
            amount: 5400,
            paymentMethod: PaymentType.transfer.dbValue,
            serverId: const Value(901),
          ),
        );

    await sut.execute(balance, payment);

    expect((await db.select(db.paymentTable).get()).map((r) => r.paymentId), [
      'from-bootstrap',
    ]);
    expect(await db.select(db.customerAccountEntryTable).get(), isEmpty);
    expect(await CustomerAccount(db).balanceOf('c-1'), 10000);
  });

  test('serverCustomerId reads the customer table', () async {
    final repository = DriftPaidLinkPaymentRepository(db);

    expect(await repository.serverCustomerId('c-1'), 29);
    expect(await repository.serverCustomerId('unknown'), isNull);
  });
}
