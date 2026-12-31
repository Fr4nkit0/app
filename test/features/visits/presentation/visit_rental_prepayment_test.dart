import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/history/presentation/providers/previous_visit_provider.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/rentals/data/repositories/rental_prepayment.repository.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/presentation/providers/sale_repository_provider.dart';
import 'package:app/features/visits/domain/models/visit_summary.dart';
import 'package:app/features/visits/presentation/providers/visit_repository_provider.dart';
import 'package:app/features/visits/presentation/screens/visit_screen.dart';
import 'package:app/features/visits/presentation/widgets/visit_record_tile.dart';

import '../../../support/container_types.dart';
import 'no_history_download.dart';

/// field-test-8 S3 (b): the visit REGISTRO lists the rental prepayments
/// recorded on that visit, read from the database.
final _now = DateTime(2026, 12, 26, 12);
final _recordedAt = DateTime(2026, 12, 26, 10);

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
  visit: VisitSummary(visitId: 'v-1', arrivedAt: _recordedAt),
);

/// Lets the in-memory database answer; its queries run outside fake time.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-1'),
            name: 'Tolaba',
            serverId: const drift.Value(10),
          ),
        );
  });
  tearDown(() => db.close());

  Future<void> prepay(String id, {required String? visitId, int periods = 2}) =>
      DriftRentalPrepaymentRepository(db).insert(
        RentalPrepayment(
          id: id,
          rentalId: 'rent-1',
          customerId: 'c-1',
          periods: periods,
          periodFee: 43000,
          amount: periods * 43000,
          method: RentalPrepaymentMethod.cash,
          recordedAt: _recordedAt,
          status: RentalPrepaymentStatus.active,
          visitId: visitId,
        ),
      );

  Future<void> pumpVisit(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          noHistoryDownload,
          databaseProvider.overrideWithValue(db),
          rentalPrepaymentsEnabledProvider.overrideWithValue(true),
          clockProvider.overrideWithValue(() => _now),
          routeStopByIdProvider('s-1').overrideWithValue(_stop),
          customerBalanceProvider('c-1').overrideWith((_) => Stream.value(0)),
          stopSalesProvider(
            's-1',
          ).overrideWith((_) => Stream.value(const <Sale>[])),
          visitPaymentsProvider(
            's-1',
          ).overrideWith((_) => Stream.value(const <Payment>[])),
          visitMovementsProvider('s-1').overrideWith((_) async => []),
          customerContainerBalancesProvider(
            'c-1',
          ).overrideWith((_) => Stream.value([])),
          containerTypesProvider.overrideWith(
            (_) => Stream.value(catalogContainerTypes),
          ),
          visitOutcomesProvider.overrideWith((_) => Stream.value(const [])),
          // The other visit's prepayment would show in VISITA ANTERIOR;
          // these tests look at this visit's REGISTRO only.
          previousVisitProvider.overrideWith((_, _) => Stream.value(null)),
        ],
        child: MaterialApp(
          theme: ThemeData(extensions: [MarilinTokens.light]),
          home: const VisitScreen(stopId: 's-1'),
        ),
      ),
    );
    await _settle(tester);
  }

  // Drift schedules a zero-duration timer when a watched query is cancelled.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  final title = find.text('Adelanto de alquiler');
  Finder inPrepayment(Finder finder) => find.descendant(
    of: find.ancestor(of: title, matching: find.byType(VisitRecordTile)),
    matching: finder,
  );

  testWidgets('a prepayment recorded on the visit is listed with its '
      'periods, method, rental and amount; one of another visit is not', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await prepay('pre-1', visitId: 's-1');
      await prepay('pre-2', visitId: 's-2', periods: 3);
    });
    await pumpVisit(tester);

    expect(find.text('REGISTRO'), findsOneWidget);
    expect(title, findsOneWidget);
    expect(
      inPrepayment(find.text('2 cuotas · Efectivo · Alquiler del dispenser')),
      findsOneWidget,
    );
    expect(inPrepayment(find.text('\$86.000')), findsOneWidget);
    expect(find.textContaining('3 cuotas'), findsNothing);
    await unmount(tester);
  });

  testWidgets('a cancelled prepayment of the visit is marked "Anulado"', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await prepay('pre-1', visitId: 's-1');
      await DriftRentalPrepaymentRepository(
        db,
      ).cancel('pre-1', at: _now, reason: 'Error');
    });
    await pumpVisit(tester);

    expect(inPrepayment(find.text('Anulado')), findsOneWidget);
    await unmount(tester);
  });
}
