import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/presentation/providers/customer_count_provider.dart';
import 'package:app/features/history/domain/previous_visit.dart';
import 'package:app/features/history/presentation/providers/previous_visit_provider.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/sales/presentation/providers/sale_repository_provider.dart';
import 'package:app/features/visits/domain/models/visit_summary.dart';
import 'package:app/features/visits/presentation/providers/visit_repository_provider.dart';
import 'package:app/features/visits/presentation/screens/visit_screen.dart';
import 'package:app/features/visits/presentation/widgets/previous_visit_section.dart';
import '../../../support/customer_balances.dart';
import 'no_history_download.dart';

final _customer = Customer(
  id: 'c-1',
  name: 'Kiosco Norte',
  addresses: const [],
  preferences: const [],
);

RouteStop _stop(StopStatus status) => RouteStop(
  id: 's-9',
  customer: _customer,
  status: status,
  scheduledAt: DateTime(2026, 12, 9, 9),
  visit: status == StopStatus.pending
      ? null
      : VisitSummary(arrivedAt: DateTime(2026, 12, 9, 9, 5)),
);

void main() {
  Future<List<PreviousVisitQuery>> pumpVisit(
    WidgetTester tester,
    StopStatus status,
  ) async {
    final queries = <PreviousVisitQuery>[];
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          noHistoryDownload,
          noActiveRentals,
          clockProvider.overrideWithValue(() => DateTime(2026, 12, 9, 11)),
          routeStopByIdProvider('s-9').overrideWithValue(_stop(status)),
          customerBalanceProvider('c-1').overrideWith((_) => Stream.value(0)),
          customerByIdProvider('c-1').overrideWith((_) => Stream.value(null)),
          stopSalesProvider('s-9').overrideWith((_) => Stream.value([])),
          visitPaymentsProvider('s-9').overrideWith((_) => Stream.value([])),
          visitMovementsProvider('s-9').overrideWith((_) async => []),
          customerContainerBalancesProvider(
            'c-1',
          ).overrideWith((_) => Stream.value([])),
          containerTypesProvider.overrideWith((_) => Stream.value([])),
          visitOutcomesProvider.overrideWith((_) => Stream.value(const [])),
          previousVisitProvider.overrideWith((ref, query) {
            queries.add(query);
            return Stream.value(
              PreviousVisit(
                date: DateTime(2026, 12, 2, 10),
                stopId: 's-2',
                outcomeName: 'Ausente',
                outcomeCode: 'absent',
              ),
            );
          }),
        ],
        child: MaterialApp(
          theme: ThemeData(extensions: [MarilinTokens.light]),
          home: const VisitScreen(stopId: 's-9'),
        ),
      ),
    );
    await tester.pump();
    return queries;
  }

  testWidgets('an open visit shows the previous one before the action', (
    tester,
  ) async {
    final queries = await pumpVisit(tester, StopStatus.pending);

    expect(queries, [(customerId: 'c-1', currentStopId: 's-9')]);
    expect(find.byType(PreviousVisitSection), findsOneWidget);
    expect(find.text('Miércoles 2/12 · hace 7 días'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('VISITA ANTERIOR')).dy,
      lessThan(tester.getTopLeft(find.text('ACCIÓN')).dy),
    );
  });

  testWidgets('a completed visit still shows the previous one', (tester) async {
    await pumpVisit(tester, StopStatus.done);

    expect(find.byType(PreviousVisitSection), findsOneWidget);
    expect(find.text('Ausente'), findsOneWidget);
  });
}
