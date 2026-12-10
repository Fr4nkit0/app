import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/presentation/providers/customer_count_provider.dart';
import 'package:app/features/history/data/repositories/customer_history_cache.dart';
import 'package:app/features/history/domain/customer_history_failure.dart';
import 'package:app/features/history/domain/models/customer_history_progress.dart';
import 'package:app/features/history/presentation/providers/customer_history_download_provider.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/sales/presentation/providers/sale_repository_provider.dart';
import 'package:app/features/visits/presentation/providers/visit_repository_provider.dart';
import 'package:app/features/visits/presentation/screens/visit_screen.dart';
import '../../../support/customer_balances.dart';
import '../../history/data/customer_history_fixture.dart';
import '../../history/data/fake_customer_history_remote.dart';

/// Lets the in-memory database answer; its queries run outside fake time.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}

const _noVisits = 'Sin visitas anteriores registradas.';
const _searching = 'Buscando visitas anteriores…';

final _stop = RouteStop(
  id: 's-9',
  customer: Customer(
    id: 'cus-1',
    name: 'Sanatorio',
    addresses: const [],
    preferences: const [],
  ),
  status: StopStatus.pending,
  scheduledAt: DateTime(2026, 12, 9, 9),
);

/// S10: VISITA ANTERIOR gets its data like Historial: what the device
/// stores plus the customer's newest server history page, downloaded when
/// it is not fresh.
void main() {
  late AppDatabase db;
  late FakeCustomerHistoryRemote remote;
  final now = DateTime(2026, 12, 9, 10);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await seedHistoryCatalogs(db);
    remote = FakeCustomerHistoryRemote();
  });
  tearDown(() => db.close());

  Future<void> pumpVisit(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          noActiveRentals,
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          customerHistoryRemoteProvider.overrideWithValue(remote),
          routeStopByIdProvider('s-9').overrideWithValue(_stop),
          customerBalanceProvider('cus-1').overrideWith((_) => Stream.value(0)),
          customerByIdProvider('cus-1').overrideWith((_) => Stream.value(null)),
          stopSalesProvider('s-9').overrideWith((_) => Stream.value([])),
          visitPaymentsProvider('s-9').overrideWith((_) => Stream.value([])),
          visitMovementsProvider('s-9').overrideWith((_) async => []),
          customerContainerBalancesProvider(
            'cus-1',
          ).overrideWith((_) => Stream.value([])),
          containerTypesProvider.overrideWith((_) => Stream.value([])),
          visitOutcomesProvider.overrideWith((_) => Stream.value(const [])),
        ],
        child: MaterialApp(
          theme: ThemeData(extensions: [MarilinTokens.light]),
          home: const VisitScreen(stopId: 's-9'),
        ),
      ),
    );
    await settle(tester);
  }

  // Drift schedules a zero-duration timer when a watched query is cancelled.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  testWidgets('a customer never downloaded asks the server for the newest '
      'page, with a loading line meanwhile, and shows its previous visit', (
    tester,
  ) async {
    final page = Completer<Map<String, dynamic>>();
    remote.answer(page);
    await pumpVisit(tester);

    expect(remote.requests, [(historyCustomerServerId, null)]);
    expect(find.text(_searching), findsOneWidget);
    expect(find.text(_noVisits), findsNothing);

    page.complete(historyPageFixture());
    await settle(tester);

    expect(find.text(_searching), findsNothing);
    expect(find.text(_noVisits), findsNothing);
    expect(find.textContaining('20/11'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('a fresh download is not repeated', (tester) async {
    await CustomerHistoryCache(db).saveProgress(
      'cus-1',
      CustomerHistoryProgress(
        lastFetchedAt: now.subtract(const Duration(minutes: 1)),
        fullyDownloaded: true,
      ),
    );
    await CustomerHistoryCache(
      db,
    ).storeRecords('cus-1', parsedFixture(nextBefore: null).records);
    await pumpVisit(tester);

    expect(remote.requests, isEmpty);
    expect(find.textContaining('20/11'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('offline shows the cached previous visit with a muted hint', (
    tester,
  ) async {
    await CustomerHistoryCache(
      db,
    ).storeRecords('cus-1', parsedFixture(nextBefore: null).records);
    remote.answer(const CustomerHistoryOffline());
    await pumpVisit(tester);

    expect(remote.requests, hasLength(1));
    expect(find.textContaining('20/11'), findsOneWidget);
    expect(find.text(offlineHistoryMessage), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('offline with nothing cached says there are no visits, with '
      'the hint', (tester) async {
    remote.answer(const CustomerHistoryOffline());
    await pumpVisit(tester);

    expect(find.text(_noVisits), findsOneWidget);
    expect(find.text(offlineHistoryMessage), findsOneWidget);
    expect(find.text(_searching), findsNothing);
    await unmount(tester);
  });

  testWidgets('"Sin visitas…" once the server confirmed it has none', (
    tester,
  ) async {
    remote.answer(emptyHistoryPage());
    await pumpVisit(tester);

    expect(remote.requests, hasLength(1));
    expect(find.text(_noVisits), findsOneWidget);
    expect(find.text(_searching), findsNothing);
    expect(find.text(offlineHistoryMessage), findsNothing);
    await unmount(tester);
  });
}
