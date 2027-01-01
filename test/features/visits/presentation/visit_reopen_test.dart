import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/presentation/providers/sale_repository_provider.dart';
import 'package:app/features/visits/domain/models/visit_outcome.dart';
import 'package:app/features/visits/domain/models/visit_summary.dart';
import 'package:app/features/visits/presentation/providers/visit_repository_provider.dart';
import 'package:app/features/visits/presentation/screens/visit_screen.dart';

import '../../../support/container_types.dart';
import 'no_history_download.dart';

const _absent = VisitOutcome(
  id: 1,
  code: 'absent',
  name: 'Ausente',
  triggersReschedule: false,
);
const _refused = VisitOutcome(
  id: 2,
  code: 'refused',
  name: 'Sin pedido',
  triggersReschedule: false,
);
const _reschedule = VisitOutcome(
  id: 3,
  code: 'reschedule',
  name: 'Reprogramar',
  triggersReschedule: true,
);

final _now = DateTime(2026, 12, 5, 15);

RouteStop _stop({
  VisitOutcome? outcome = _absent,
  DateTime? arrivedAt,
  List<PaymentMethod> saleMethods = const [],
  StopStatus status = StopStatus.done,
  int cancelledDeliveries = 0,
}) => RouteStop(
  id: 's-1',
  customer: Customer(
    id: 'c-1',
    name: 'Tolaba',
    addresses: const [],
    preferences: const [],
  ),
  status: status,
  scheduledAt: DateTime(2026, 12, 5, 9),
  visit: VisitSummary(
    visitId: 'v-1',
    arrivedAt: arrivedAt ?? DateTime(2026, 12, 5, 10),
    outcome: outcome,
    saleMethods: saleMethods,
    cancelledDeliveries: cancelledDeliveries,
  ),
);

/// S3 (#11): a stop closed today as Ausente or Sin pedido can be reopened
/// to register a sale, a payment or a return.
void main() {
  Future<void> pumpVisit(
    WidgetTester tester,
    RouteStop stop, {
    int balance = 0,
  }) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          noHistoryDownload,
          clockProvider.overrideWithValue(() => _now),
          routeStopByIdProvider('s-1').overrideWithValue(stop),
          customerBalanceProvider(
            'c-1',
          ).overrideWith((_) => Stream.value(balance)),
          stopSalesProvider('s-1').overrideWith((_) => Stream.value([])),
          visitPaymentsProvider('s-1').overrideWith((_) => Stream.value([])),
          visitMovementsProvider('s-1').overrideWith((_) async => []),
          customerContainerBalancesProvider(
            'c-1',
          ).overrideWith((_) => Stream.value([])),
          containerTypesProvider.overrideWith(
            (_) => Stream.value(catalogContainerTypes),
          ),
          visitOutcomesProvider.overrideWith(
            (_) => Stream.value(const [_absent, _refused, _reschedule]),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData(extensions: [MarilinTokens.light]),
          home: const VisitScreen(stopId: 's-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final reopen = find.text('Reabrir visita');

  testWidgets('a stop closed today as Ausente offers to reopen it, with a '
      'note of how it was', (tester) async {
    await pumpVisit(tester, _stop());

    expect(find.text('Estaba como Ausente'), findsOneWidget);
    expect(reopen, findsOneWidget);
    expect(find.text('Vender'), findsNothing);
  });

  testWidgets('reopening offers Vender, Cobrar and Retorno', (tester) async {
    await pumpVisit(tester, _stop(outcome: _refused), balance: 1500);

    expect(find.text('Estaba como Sin pedido'), findsOneWidget);
    await tester.tap(reopen);
    await tester.pumpAndSettle();

    expect(find.text('Vender'), findsOneWidget);
    expect(find.text('Cobrar'), findsOneWidget);
    expect(find.text('Retorno'), findsOneWidget);
    expect(reopen, findsNothing);
  });

  testWidgets('without debt there is nothing to collect', (tester) async {
    await pumpVisit(tester, _stop());

    await tester.tap(reopen);
    await tester.pumpAndSettle();

    expect(find.text('Vender'), findsOneWidget);
    expect(find.text('Cobrar'), findsNothing);
    expect(find.text('Retorno'), findsOneWidget);
  });

  testWidgets('a visit of another day cannot be reopened', (tester) async {
    await pumpVisit(tester, _stop(arrivedAt: DateTime(2026, 12, 4, 18)));

    expect(reopen, findsNothing);
    expect(find.text('Estaba como Ausente'), findsNothing);
  });

  testWidgets('a rescheduled stop cannot be reopened', (tester) async {
    await pumpVisit(
      tester,
      _stop(outcome: _reschedule, status: StopStatus.rescheduled),
    );

    expect(reopen, findsNothing);
  });

  testWidgets('a delivered visit cannot be reopened', (tester) async {
    await pumpVisit(
      tester,
      _stop(outcome: null, saleMethods: [PaymentMethod.cash]),
    );

    expect(reopen, findsNothing);
  });

  final sellAgain = find.text('Nueva venta');

  testWidgets('a delivered visit of today whose sales were all cancelled '
      'offers a new sale', (tester) async {
    await pumpVisit(tester, _stop(outcome: null, cancelledDeliveries: 1));

    expect(sellAgain, findsOneWidget);
    expect(reopen, findsNothing);
  });

  testWidgets('a delivered visit with a sale still confirmed does not offer '
      'a new sale', (tester) async {
    await pumpVisit(
      tester,
      _stop(
        outcome: null,
        saleMethods: [PaymentMethod.cash],
        cancelledDeliveries: 1,
      ),
    );

    expect(sellAgain, findsNothing);
  });

  testWidgets('a delivered visit of another day does not offer a new sale', (
    tester,
  ) async {
    await pumpVisit(
      tester,
      _stop(
        outcome: null,
        arrivedAt: DateTime(2026, 12, 4, 18),
        cancelledDeliveries: 1,
      ),
    );

    expect(sellAgain, findsNothing);
  });

  testWidgets('a visit closed as Ausente does not offer a new sale before '
      'it is reopened', (tester) async {
    await pumpVisit(tester, _stop());

    expect(sellAgain, findsNothing);
  });

  testWidgets('a visit closed without outcome and nothing cancelled, as when '
      'the customer was disabled, does not offer a new sale', (tester) async {
    await pumpVisit(tester, _stop(outcome: null));

    expect(sellAgain, findsNothing);
  });
}
