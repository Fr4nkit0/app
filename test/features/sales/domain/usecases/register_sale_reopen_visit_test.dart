import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/sales/data/repositories/drift.sale.repository.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/visits/data/repositories/drift_visit.repository.dart';
import 'package:app/features/visits/domain/models/visit.dart';
import 'package:app/features/visits/domain/models/visit_type.dart';
import 'package:app/features/visits/domain/usecases/reopen_visit_outcome.usecase.dart';

/// Records the sale through Drift, then fails before the unit of work ends.
class _FailingSaleRepository extends DriftSaleRepository {
  _FailingSaleRepository(super.db);

  @override
  Future<void> saveSale(Sale sale) async {
    await super.saveSale(sale);
    throw Exception('disk full');
  }
}

/// S3 (#11): a sale on a stop closed today as Ausente or Sin pedido turns
/// its visit into a delivered one, queued before the sale.
void main() {
  late AppDatabase db;
  late DriftVisitRepository visits;
  late PendingChangeRepository queue;

  final today = DateTime(2026, 12, 5, 15);
  final customer = Customer(
    id: 'c-1',
    name: 'Tolaba',
    addresses: const [],
    preferences: const [],
  );

  RegisterSaleUseCase useCase({DriftSaleRepository? saleRepo}) =>
      RegisterSaleUseCase(
        saleRepo: saleRepo ?? DriftSaleRepository(db),
        paymentRepo: DriftPaymentRepository(db),
        inventoryRepo: DriftInventoryRepository(db),
        transaction: driftTransactionRunner(db),
        reopenVisit: ReopenVisitOutcome(visitRepo: visits, now: () => today),
      );

  Sale sale() => Sale(
    id: 'sale-1',
    customer: customer,
    items: const [
      SaleItem(
        product: Product(
          id: 'p-1',
          name: 'Bidón 20L',
          unitLabel: 'u',
          price: 1900,
        ),
        quantity: 2,
      ),
    ],
    total: 3800,
    paymentMethod: PaymentMethod.cash,
    date: today,
    visitId: 's-1',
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
    test('a sale on a stop closed today as $name delivers the visit and '
        'queues its edit before the sale', () async {
      await closedVisit(outcomeId: outcomeId);

      await useCase().execute(sale());

      final row = await visit();
      expect(row.outcomeId, isNull);
      expect(row.visitType, VisitType.sale.name);
      expect(row.observations, 'Antes: $name');
      expect(row.lastModifiedDate, today);
      expect(await db.select(db.saleTable).get(), hasLength(1));

      final pending = await queue.getPending();
      final visitEdit = pending.singleWhere(
        (c) =>
            c.entity == PendingEntity.visit && c.action == PendingAction.update,
      );
      final others = pending.where((c) => c.entity != PendingEntity.visit);
      expect(others, isNotEmpty);
      expect(
        others.every((c) => c.id > visitEdit.id),
        isTrue,
        reason: 'the visit edit is queued before the sale and its payments',
      );
    });
  }

  test('a Reprogramar visit keeps its outcome', () async {
    await closedVisit(outcomeId: 3);

    await useCase().execute(sale());

    expect((await visit()).outcomeId, 3);
    expect(
      (await queue.getPending()).where((c) => c.entity == PendingEntity.visit),
      hasLength(1), // only the original insert
    );
  });

  test('a visit of another day keeps its outcome', () async {
    await closedVisit(outcomeId: 1, arrivedAt: DateTime(2026, 12, 4, 10));

    await useCase().execute(sale());

    expect((await visit()).outcomeId, 1);
  });

  test('a failed sale leaves the visit as it was', () async {
    await closedVisit(outcomeId: 1);

    await expectLater(
      useCase(saleRepo: _FailingSaleRepository(db)).execute(sale()),
      throwsException,
    );

    final row = await visit();
    expect(row.outcomeId, 1);
    expect(row.observations, isNull);
    expect(
      (await queue.getPending()).where(
        (c) =>
            c.entity == PendingEntity.visit && c.action == PendingAction.update,
      ),
      isEmpty,
    );
  });
}
