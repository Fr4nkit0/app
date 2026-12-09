import 'package:drift/drift.dart' show OrderingTerm;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/payments/domain/usecases/register_debt_payment.usecase.dart';

/// S1 (#15): a debt payment by transfer keeps the day of the transfer.
void main() {
  late AppDatabase db;
  late DriftPaymentRepository repo;
  final at = DateTime(2026, 12, 4, 9, 30);

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = DriftPaymentRepository(db);
  });
  tearDown(() => db.close());

  RegisterDebtPaymentUseCase useCase() {
    var next = 0;
    return RegisterDebtPaymentUseCase(
      paymentRepo: repo,
      transaction: driftTransactionRunner(db),
      now: () => at,
      newId: () => 'pay-${next++}',
    );
  }

  test('a mixed payment stores the transfer date on its transfer only and '
      'reads it back', () async {
    await useCase().execute(
      customerId: 'cust-1',
      split: PaymentSplit(
        cash: 300,
        transfer: 700,
        transferDate: DateTime(2026, 12, 2),
      ),
      visitId: 'v1',
    );

    final rows = await (db.select(
      db.paymentTable,
    )..orderBy([(t) => OrderingTerm.asc(t.createdAt)])).get();
    expect(rows.map((r) => (r.paymentMethod, r.transferDate)), [
      ('EFECTIVO', null),
      ('TRANSFERENCIA', DateTime(2026, 12, 2)),
    ]);
    final read = await repo.getVisitPayments('v1');
    expect(
      {for (final p in read) p.type: p.transferDate},
      {PaymentType.cash: null, PaymentType.transfer: DateTime(2026, 12, 2)},
    );
  });

  test('a transfer date after the payment is rejected and nothing is '
      'recorded', () async {
    await expectLater(
      useCase().execute(
        customerId: 'cust-1',
        split: PaymentSplit(transfer: 700, transferDate: DateTime(2026, 12, 5)),
      ),
      throwsA(
        isA<ValidationFailure>().having(
          (f) => f.message,
          'message',
          'La fecha de la transferencia no puede ser posterior al pago.',
        ),
      ),
    );
    expect(await db.select(db.paymentTable).get(), isEmpty);
    expect(await db.select(db.pendingChangeTable).get(), isEmpty);
    expect(await db.select(db.customerBalanceTable).get(), isEmpty);
  });

  test('a transfer date more than 30 days before the payment is rejected '
      'and nothing is recorded', () async {
    await expectLater(
      useCase().execute(
        customerId: 'cust-1',
        split: PaymentSplit(transfer: 700, transferDate: DateTime(2026, 11, 3)),
      ),
      throwsA(
        isA<ValidationFailure>().having(
          (f) => f.message,
          'message',
          'La fecha de la transferencia no puede ser de más de 30 días antes '
              'del pago.',
        ),
      ),
    );
    expect(await db.select(db.paymentTable).get(), isEmpty);
    expect(await db.select(db.pendingChangeTable).get(), isEmpty);
  });

  test('the queued change of a dated transfer is the same as before', () async {
    await useCase().execute(
      customerId: 'cust-1',
      split: PaymentSplit(transfer: 700, transferDate: DateTime(2026, 12, 2)),
    );

    final change = await db.select(db.pendingChangeTable).getSingle();
    expect(change.payload, isNot(contains('transferDate')));
    expect(change.payload, isNot(contains('transfer_date')));
  });
}
