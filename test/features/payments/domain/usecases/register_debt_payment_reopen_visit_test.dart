import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/payments/domain/usecases/register_debt_payment.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/visits/data/repositories/drift_visit.repository.dart';
import 'package:app/features/visits/domain/models/visit.dart';
import 'package:app/features/visits/domain/models/visit_type.dart';
import 'package:app/features/visits/domain/usecases/reopen_visit_outcome.usecase.dart';

/// S3 (#11): a debt payment on a stop closed today as Ausente or Sin pedido
/// turns its visit into a delivered one, queued before the payment.
void main() {
  late AppDatabase db;
  late DriftVisitRepository visits;
  late PendingChangeRepository queue;

  final today = DateTime(2026, 12, 5, 15);

  RegisterDebtPaymentUseCase useCase() => RegisterDebtPaymentUseCase(
    paymentRepo: DriftPaymentRepository(db),
    transaction: driftTransactionRunner(db),
    now: () => today,
    newId: () => 'pay-1',
    reopenVisit: ReopenVisitOutcome(visitRepo: visits, now: () => today),
  );

  Future<void> closedVisit({required int outcomeId, DateTime? arrivedAt}) =>
      visits.recordVisit(
        Visit(
          visitId: 'v-1',
          routeStopId: 's-1',
          customerId: 'c-1',
          visitType: VisitType.visit,
          outcomeId: outcomeId,
          arrivedAt: arrivedAt ?? DateTime(2026, 12, 5, 10),
          observations: 'Timbre sin respuesta',
        ),
      );

  Future<VisitTableData> visit() => db.select(db.visitTable).getSingle();

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    visits = DriftVisitRepository(db);
    queue = DriftPendingChangeRepository(db);
    for (final (id, code, name, reschedule) in [
      (1, 'absent', 'Ausente', false),
      (2, 'refused', 'Sin pedido', false),
      (3, 'reschedule', 'Reprogramar', true),
    ]) {
      await db
          .into(db.visitOutcomeTable)
          .insert(
            VisitOutcomeTableCompanion.insert(
              id: drift.Value(id),
              code: drift.Value(code),
              name: name,
              triggersReschedule: drift.Value(reschedule),
            ),
          );
    }
  });
  tearDown(() => db.close());

  for (final (outcomeId, name) in [(1, 'Ausente'), (2, 'Sin pedido')]) {
    test('a debt payment on a stop closed today as $name delivers the visit '
        'and queues its edit before the payment', () async {
      await closedVisit(outcomeId: outcomeId);

      await useCase().execute(
        customerId: 'c-1',
        split: const PaymentSplit(cash: 500),
        visitId: 's-1',
      );

      final row = await visit();
      expect(row.outcomeId, isNull);
      expect(row.visitType, VisitType.sale.name);
      expect(row.observations, 'Timbre sin respuesta · Antes: $name');
      expect(row.lastModifiedDate, today);

      final pending = await queue.getPending();
      final visitEdit = pending.singleWhere(
        (c) =>
            c.entity == PendingEntity.visit && c.action == PendingAction.update,
      );
      final payment = pending.singleWhere(
        (c) => c.entity == PendingEntity.payment,
      );
      expect(visitEdit.id, lessThan(payment.id));
    });
  }

  test('a Reprogramar visit keeps its outcome', () async {
    await closedVisit(outcomeId: 3);

    await useCase().execute(
      customerId: 'c-1',
      split: const PaymentSplit(cash: 500),
      visitId: 's-1',
    );

    expect((await visit()).outcomeId, 3);
  });

  test('a visit of another day keeps its outcome', () async {
    await closedVisit(outcomeId: 2, arrivedAt: DateTime(2026, 12, 4, 10));

    await useCase().execute(
      customerId: 'c-1',
      split: const PaymentSplit(cash: 500),
      visitId: 's-1',
    );

    expect((await visit()).outcomeId, 2);
  });

  test('a payment without a visit changes no visit', () async {
    await closedVisit(outcomeId: 1);

    await useCase().execute(
      customerId: 'c-1',
      split: const PaymentSplit(cash: 500),
    );

    expect((await visit()).outcomeId, 1);
  });
}
