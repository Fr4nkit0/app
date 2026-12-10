import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/presentation/providers/customer_count_provider.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/presentation/providers/history_repository_provider.dart';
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
import '../../history/support/memory_customer_records.dart';
import 'no_history_download.dart';

final _customer = Customer(
  id: 'c-1',
  name: 'Kiosco Norte',
  addresses: const [],
  preferences: const [],
);

/// Ana Escudero's new stop of today, after a same-day reschedule (L9).
final _stop = RouteStop(
  id: 's-new',
  customer: _customer,
  status: StopStatus.pending,
  scheduledAt: DateTime(2026, 12, 10, 9),
  rescheduledFromStopId: 's-original',
);

void main() {
  testWidgets("VISITA ANTERIOR shows the 7/12 visit, not today's reschedule "
      'original (S13)', (tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          noHistoryDownload,
          noActiveRentals,
          clockProvider.overrideWithValue(() => DateTime(2026, 12, 10, 11)),
          routeStopByIdProvider('s-new').overrideWithValue(_stop),
          customerBalanceProvider('c-1').overrideWith((_) => Stream.value(0)),
          customerByIdProvider('c-1').overrideWith((_) => Stream.value(null)),
          stopSalesProvider('s-new').overrideWith((_) => Stream.value([])),
          visitPaymentsProvider('s-new').overrideWith((_) => Stream.value([])),
          visitMovementsProvider('s-new').overrideWith((_) async => []),
          customerContainerBalancesProvider(
            'c-1',
          ).overrideWith((_) => Stream.value([])),
          containerTypesProvider.overrideWith((_) => Stream.value([])),
          visitOutcomesProvider.overrideWith((_) => Stream.value(const [])),
          historyRepositoryProvider.overrideWithValue(
            MemoryCustomerRecords([
              CustomerRecord(
                id: 'visit-original',
                type: CustomerRecordType.visit,
                date: DateTime(2026, 12, 10, 9, 30),
                stopId: 's-original',
                outcomeName: 'Reprogramar',
                outcomeCode: 'reschedule',
                outcomeTriggersReschedule: true,
              ),
              CustomerRecord(
                id: 'visit-7',
                type: CustomerRecordType.visit,
                date: DateTime(2026, 12, 7, 11),
                stopId: 's-7',
                outcomeName: 'Ausente',
                outcomeCode: 'absent',
              ),
            ]),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData(extensions: [MarilinTokens.light]),
          home: const VisitScreen(stopId: 's-new'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byType(PreviousVisitSection), findsOneWidget);
    expect(find.text('Lunes 7/12 · hace 3 días'), findsOneWidget);
    expect(find.textContaining('10/12'), findsNothing);
    expect(find.text('Reprogramada'), findsNothing);
    // The history download is opened after the first frame.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
