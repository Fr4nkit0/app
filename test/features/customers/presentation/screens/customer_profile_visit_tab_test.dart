import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/presentation/screens/customer_profile_screen.dart';
import 'package:app/features/history/domain/customer_history_failure.dart';
import 'package:app/features/history/presentation/providers/customer_history_download_provider.dart';
import 'package:app/features/visits/presentation/widgets/previous_visit_section.dart';
import 'package:app/features/visits/presentation/widgets/visit_record_tile.dart';

import '../../../history/data/customer_history_fixture.dart';
import '../../../history/data/fake_customer_history_remote.dart';

/// Lets the in-memory database answer; its queries run outside fake time.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}

const _noVisits = 'Sin visitas registradas.';

/// S10/S13: the profile's Visita tab lists the customer's visits, the
/// newest expanded like the visit screen's VISITA ANTERIOR, with the data
/// strategy of Historial.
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

  Future<void> pumpProfile(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          customerHistoryRemoteProvider.overrideWithValue(remote),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const CustomerProfileScreen(customerId: 'cus-1'),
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

  Future<void> openVisitTab(WidgetTester tester) async {
    final tab = find.byKey(const ValueKey('profile-tab-visit'));
    await tester.ensureVisible(tab);
    await tester.pump();
    await tester.tap(tab);
    await settle(tester);
  }

  testWidgets('after Historial downloaded, the Visita tab does not ask '
      'again and lists the visits, the newest expanded with its records', (
    tester,
  ) async {
    remote.answer(historyPageFixture(nextBefore: null));
    await pumpProfile(tester);
    await openVisitTab(tester);

    expect(remote.requests, hasLength(1));
    // The list of visits (S13): 20/11, the 18/11 off-route rental delivery
    // and both 10/11 stops, the newest card expanded.
    expect(find.byType(PreviousVisitCard), findsNWidgets(4));
    expect(find.textContaining('20/11'), findsOneWidget);
    expect(find.textContaining('Con venta'), findsOneWidget);
    // Expanded: the sales with their method badge, the payment and the
    // returns, read-only.
    expect(find.byType(VisitRecordTile), findsWidgets);
    expect(find.text('Venta'), findsNWidgets(2));
    expect(find.text('Anulada'), findsWidgets);
    expect(find.textContaining('Cobro'), findsOneWidget);
    expect(find.text('Devolución de envases'), findsWidgets);
    expect(find.textContaining('Anular'), findsNothing);
    // The one-line summary is gone.
    expect(find.text('Última visita'), findsNothing);
    await unmount(tester);
  });

  testWidgets('a stale history is downloaded when the Visita tab opens', (
    tester,
  ) async {
    remote
      ..answer(const CustomerHistoryOffline())
      ..answer(historyPageFixture(nextBefore: null));
    await pumpProfile(tester);
    await openVisitTab(tester);

    expect(remote.requests, hasLength(2));
    expect(find.textContaining('20/11'), findsOneWidget);
    expect(find.text(_noVisits), findsNothing);
    await unmount(tester);
  });

  testWidgets('offline with nothing cached says there are no visits, with '
      'the offline hint', (tester) async {
    remote
      ..answer(const CustomerHistoryOffline())
      ..answer(const CustomerHistoryOffline());
    await pumpProfile(tester);
    await openVisitTab(tester);

    expect(find.text(_noVisits), findsOneWidget);
    expect(find.text(offlineHistoryMessage), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('"Sin visitas…" once the server confirmed it has none', (
    tester,
  ) async {
    remote = FakeCustomerHistoryRemote.alwaysEmpty();
    await pumpProfile(tester);
    await openVisitTab(tester);

    expect(find.text(_noVisits), findsOneWidget);
    expect(find.text(offlineHistoryMessage), findsNothing);
    await unmount(tester);
  });
}
