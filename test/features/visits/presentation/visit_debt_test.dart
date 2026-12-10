import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/customers/presentation/providers/customer_count_provider.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/history/presentation/providers/previous_visit_provider.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/sales/presentation/providers/sale_repository_provider.dart';
import 'package:app/features/visits/presentation/providers/visit_repository_provider.dart';
import 'package:app/features/visits/presentation/screens/visit_screen.dart';
import 'package:app/features/visits/presentation/widgets/visit_credit_banner.dart';
import 'package:app/features/visits/presentation/widgets/visit_debt_banner.dart';
import '../../../support/customer_balances.dart';
import 'no_history_download.dart';

/// The stop carries a debt cached when the route was loaded; the visit must
/// ignore it and read the customer account only (S29).
final _stop = RouteStop(
  id: 's-1',
  customer: Customer(
    id: 'c-1',
    name: 'Kiosco Norte',
    addresses: const [],
    preferences: const [],
    debtAmount: 800,
  ),
  status: StopStatus.pending,
  scheduledAt: DateTime(2026, 10, 28, 9),
);

void main() {
  Future<void> pumpVisit(WidgetTester tester, Stream<int> balance) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          noHistoryDownload,
          noActiveRentals,
          routeStopByIdProvider('s-1').overrideWithValue(_stop),
          customerBalanceProvider('c-1').overrideWith((_) => balance),
          customerByIdProvider('c-1').overrideWith((_) => Stream.value(null)),
          stopSalesProvider('s-1').overrideWith((_) => Stream.value([])),
          visitPaymentsProvider('s-1').overrideWith((_) => Stream.value([])),
          visitMovementsProvider('s-1').overrideWith((_) async => []),
          customerContainerBalancesProvider(
            'c-1',
          ).overrideWith((_) => Stream.value([])),
          containerTypesProvider.overrideWith((_) => Stream.value([])),
          visitOutcomesProvider.overrideWith((_) => Stream.value(const [])),
          previousVisitProvider.overrideWith((_, _) => Stream.value(null)),
        ],
        child: MaterialApp(
          theme: ThemeData(extensions: [MarilinTokens.light]),
          home: const VisitScreen(stopId: 's-1'),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('shows the debt of the customer account', (tester) async {
    await pumpVisit(tester, Stream.value(1500));

    final banner = tester.widget<VisitDebtBanner>(find.byType(VisitDebtBanner));
    expect(banner.debtAmount, 1500);
    expect(find.text('Debe \$1.500'), findsOneWidget);
    expect(find.byType(VisitCreditBanner), findsNothing);
  });

  testWidgets('an account of 0 hides the stop debt', (tester) async {
    await pumpVisit(tester, Stream.value(0));

    expect(find.byType(VisitDebtBanner), findsNothing);
    // Nothing either for an account in balance (S9).
    expect(find.byType(VisitCreditBanner), findsNothing);
    expect(find.textContaining('Saldo a favor'), findsNothing);
  });

  testWidgets('a credit in favor shows "Saldo a favor" in CUENTA Y ENVASES, '
      'no debt (S9)', (tester) async {
    await pumpVisit(tester, Stream.value(-2300));

    expect(find.byType(VisitDebtBanner), findsNothing);
    final banner = tester.widget<VisitCreditBanner>(
      find.byType(VisitCreditBanner),
    );
    expect(banner.creditAmount, 2300);
    expect(find.text('Saldo a favor \$2.300'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(VisitCreditBanner)).dy,
      greaterThan(tester.getTopLeft(find.text('CUENTA Y ENVASES')).dy),
    );
  });

  testWidgets('while the account loads the stop debt is not shown', (
    tester,
  ) async {
    await pumpVisit(tester, const Stream<int>.empty());

    expect(find.byType(VisitDebtBanner), findsNothing);
  });
}
