import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/payments/domain/usecases/register_debt_payment.usecase.dart';
import 'package:app/features/route/data/repositories/drift_route_repository.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/sync/pull/pull_applier.dart' show dateOnly;
import 'package:app/features/visits/data/repositories/drift_visit.repository.dart';
import 'package:app/features/visits/domain/models/visit.dart';
import 'package:app/features/visits/domain/models/visit_type.dart';
import 'package:app/features/visits/domain/usecases/reopen_visit_outcome.usecase.dart';
import 'package:app/features/visits/presentation/visit_outcome_display.dart';

import '../../../../support/seed_customers.dart';

/// S3 (#11): the route reflects a stop closed as Ausente that turned into an
/// operation later the same day.
void main() {
  late AppDatabase db;
  late DriftRouteRepository routes;
  late DriftVisitRepository visits;

  final now = DateTime.now();

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    routes = DriftRouteRepository(db);
    visits = DriftVisitRepository(db);
    await seedTestCustomers(db);
    await db
        .into(db.visitOutcomeTable)
        .insert(
          VisitOutcomeTableCompanion.insert(
            id: const drift.Value(1),
            code: const drift.Value('absent'),
            name: 'Ausente',
          ),
        );
    await db
        .into(db.routeTable)
        .insert(
          RouteTableCompanion.insert(
            routeId: const drift.Value('route-today'),
            route_date: dateOnly(now),
          ),
        );
    await db
        .into(db.routeStopTable)
        .insert(
          RouteStopTableCompanion.insert(
            routeStopId: const drift.Value('stop-1'),
            routeId: 'route-today',
            customerId: 'mock-customer-1',
            sequence: 1,
            status: const drift.Value('done'),
            scheduledAt: DateTime(now.year, now.month, now.day, 9),
          ),
        );
    await visits.recordVisit(
      Visit(
        visitId: 'v-1',
        routeStopId: 'stop-1',
        customerId: 'mock-customer-1',
        visitType: VisitType.visit,
        outcomeId: 1,
        arrivedAt: now.subtract(const Duration(minutes: 1)),
      ),
    );
  });
  tearDown(() => db.close());

  Future<RouteStop> stop() async => (await routes.watchDayStops().first).single;

  test('after a debt payment the stop is done and delivered, not '
      'Ausente', () async {
    final before = await stop();
    expect(before.visit!.outcome?.name, 'Ausente');
    expect(visitSummaryLine(before.visit!), 'Ausente');

    await RegisterDebtPaymentUseCase(
      paymentRepo: DriftPaymentRepository(db),
      transaction: driftTransactionRunner(db),
      reopenVisit: ReopenVisitOutcome(visitRepo: visits),
    ).execute(
      customerId: 'mock-customer-1',
      split: const PaymentSplit(cash: 500),
      visitId: 'stop-1',
    );

    final after = await stop();
    expect(after.status, StopStatus.done);
    expect(after.countsAsPending, isFalse);
    expect(after.visit!.outcome, isNull);
    expect(after.visit!.collected, 500);
    expect(after.visit!.notes, 'Antes: Ausente');
    expect(visitSummaryLine(after.visit!), r'Cobró $500');
    // Delivered: no longer offered as an editable visit without sale.
    expect(after.visit!.isEditableOn(now), isFalse);
  });

  test('a cancelled sale of the visit is counted apart from the confirmed '
      'ones', () async {
    Future<void> sale(String id, String status) => db
        .into(db.saleTable)
        .insert(
          SaleTableCompanion.insert(
            saleId: drift.Value(id),
            customerId: 'mock-customer-1',
            visitId: const drift.Value('stop-1'),
            totalAmount: 1000,
            paymentMethod: 'cash',
            quantity: 1,
            shipping_amount: 0,
            status: drift.Value(status),
          ),
        );
    await sale('sale-a', 'CANCELLED');

    final cancelled = (await stop()).visit!;
    expect(cancelled.cancelledDeliveries, 1);
    expect(cancelled.hasSales, isFalse);

    await sale('sale-b', 'CONFIRMED');

    final resold = (await stop()).visit!;
    expect(resold.cancelledDeliveries, 1);
    expect(resold.hasSales, isTrue);
  });
}
