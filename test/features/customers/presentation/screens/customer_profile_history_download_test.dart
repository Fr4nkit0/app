import 'dart:async';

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

/// [count] visits older than the fixture's, newest first, as a page body.
Map<String, dynamic> olderVisits(
  int count, {
  required int firstId,
  String? nextBefore,
}) => {
  'data': {
    'visits': [
      for (var i = 0; i < count; i++)
        {
          'id': firstId + i,
          'client_uuid': null,
          'customer_id': historyCustomerServerId,
          'outcome_id': 2,
          'arrived_at': DateTime.utc(
            2026,
            10,
            1,
          ).subtract(Duration(hours: i)).toIso8601String(),
        },
    ],
  },
  'meta': {'next_before': nextBefore},
  'message': null,
};

/// S3: the Historial tab of the profile downloads the customer's server
/// history and shows it paginated with what the device stores.
void main() {
  late AppDatabase db;
  late FakeCustomerHistoryRemote remote;
  var now = DateTime(2026, 12, 9, 10);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await seedHistoryCatalogs(db);
    remote = FakeCustomerHistoryRemote();
    now = DateTime(2026, 12, 9, 10);
  });
  tearDown(() => db.close());

  Future<void> pumpProfile(WidgetTester tester) async {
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

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> openTab(WidgetTester tester, String label) async {
    final tab = find.text(label).first;
    await tester.ensureVisible(tab);
    await tester.pump();
    await tester.tap(tab);
    await settle(tester);
  }

  testWidgets('opening the tab downloads the newest page and lists it, '
      'with a loading row meanwhile', (tester) async {
    final page = Completer<Map<String, dynamic>>();
    remote.answer(page);
    await pumpProfile(tester);

    expect(remote.requests, [(historyCustomerServerId, null)]);
    expect(find.text('Descargando historial…'), findsOneWidget);
    expect(find.text('Sin actividad reciente'), findsNothing);

    page.complete(historyPageFixture());
    await settle(tester);

    expect(find.text('Descargando historial…'), findsNothing);
    expect(find.byType(VisitRecordTile), findsNWidgets(11));
    expect(find.textContaining('Dejó en portería'), findsOneWidget);
    expect(find.textContaining('2 × Agua 20L'), findsNWidgets(1));
    expect(find.text('Corrección de saldo'), findsOneWidget);
    expect(find.textContaining('Envases Bidón 20L: 3 → 5'), findsOneWidget);
    expect(find.text('Anulada'), findsWidgets);
    // Another driver's or the office's records are read-only.
    expect(find.textContaining('Anular'), findsNothing);
    await unmount(tester);
  });

  testWidgets('a recent download is not repeated when the tab opens '
      'again', (tester) async {
    remote.answer(historyPageFixture(nextBefore: null));
    await pumpProfile(tester);
    await openTab(tester, 'Datos');
    await openTab(tester, 'Historial');

    expect(remote.requests, hasLength(1));
    expect(find.byType(VisitRecordTile), findsNWidgets(11));
    await unmount(tester);
  });

  testWidgets('"Ver más" shows more stored records first and downloads the '
      'next page once they run out', (tester) async {
    remote
      ..answer({
        ...historyPageFixture(),
        'data': {
          ...historyPageFixture()['data'] as Map<String, dynamic>,
          'visits': [
            ...(historyPageFixture()['data'] as Map)['visits'] as List,
            ...(olderVisits(15, firstId: 2000)['data'] as Map)['visits']
                as List,
          ],
        },
        'meta': {'next_before': '2026-09-30T10:00:00Z'},
      })
      ..answer(olderVisits(5, firstId: 3000));
    await pumpProfile(tester);

    expect(find.byType(VisitRecordTile), findsNWidgets(20));
    await tapVisible(tester, find.text('Ver más'));

    // The other 6 downloaded records, without asking the server.
    expect(remote.requests, hasLength(1));
    expect(find.byType(VisitRecordTile), findsNWidgets(26));

    await tapVisible(tester, find.text('Ver más'));

    expect(remote.requests, [
      (historyCustomerServerId, null),
      (historyCustomerServerId, '2026-09-30T10:00:00Z'),
    ]);
    expect(find.byType(VisitRecordTile), findsNWidgets(31));
    // The server has nothing older.
    expect(find.text('Ver más'), findsNothing);
    await unmount(tester);
  });

  testWidgets('a failed download shows why inline and "Reintentar" '
      'downloads again', (tester) async {
    remote
      ..answer(const CustomerHistoryUnavailable())
      ..answer(historyPageFixture(nextBefore: null));
    await pumpProfile(tester);

    expect(find.text('No pudimos descargar el historial.'), findsOneWidget);
    expect(find.text('Sin actividad reciente'), findsNothing);

    await tapVisible(tester, find.text('Reintentar'));

    expect(remote.requests, hasLength(2));
    expect(find.text('No pudimos descargar el historial.'), findsNothing);
    expect(find.byType(VisitRecordTile), findsNWidgets(11));
    await unmount(tester);
  });

  testWidgets('a failed "Ver más" keeps the list and retries the same '
      'page', (tester) async {
    remote
      ..answer(historyPageFixture())
      ..answer(const CustomerHistoryNotFound())
      ..answer(olderVisits(2, firstId: 3000));
    await pumpProfile(tester);

    await tapVisible(tester, find.text('Ver más'));

    expect(
      find.text(
        'Este cliente no está en tus rutas: no se puede descargar su '
        'historial.',
      ),
      findsOneWidget,
    );
    expect(find.byType(VisitRecordTile), findsNWidgets(11));

    await tapVisible(tester, find.text('Reintentar'));

    expect(remote.requests.last, (
      historyCustomerServerId,
      '2026-11-10T09:00:00Z',
    ));
    expect(remote.requests.where((r) => r.$2 != null), hasLength(2));
    expect(find.byType(VisitRecordTile), findsNWidgets(13));
    await unmount(tester);
  });

  testWidgets('offline, what is stored shows with a muted hint', (
    tester,
  ) async {
    remote
      ..answer(historyPageFixture(nextBefore: null))
      ..answer(const CustomerHistoryOffline());
    await pumpProfile(tester);
    // An hour later the server cannot be reached.
    now = now.add(const Duration(hours: 1));
    await openTab(tester, 'Datos');
    await openTab(tester, 'Historial');

    expect(remote.requests, hasLength(2));
    expect(
      find.text('Sin conexión: se muestra lo guardado en el teléfono'),
      findsOneWidget,
    );
    expect(find.byType(VisitRecordTile), findsNWidgets(11));
    expect(find.text('Reintentar'), findsNothing);
    await unmount(tester);
  });

  testWidgets('offline with nothing stored shows the empty state and the '
      'hint', (tester) async {
    remote.answer(const CustomerHistoryOffline());
    await pumpProfile(tester);

    expect(find.text('Sin actividad reciente'), findsOneWidget);
    expect(
      find.text('Sin conexión: se muestra lo guardado en el teléfono'),
      findsOneWidget,
    );
    await unmount(tester);
  });

  testWidgets('the empty state shows only once the server confirmed there '
      'is nothing', (tester) async {
    final page = Completer<Map<String, dynamic>>();
    remote.answer(page);
    await pumpProfile(tester);

    expect(find.text('Sin actividad reciente'), findsNothing);
    expect(find.text('Descargando historial…'), findsOneWidget);

    page.complete(emptyHistoryPage());
    await settle(tester);

    expect(find.text('Sin actividad reciente'), findsOneWidget);
    expect(find.text('Descargando historial…'), findsNothing);
    expect(find.text('Ver más'), findsNothing);
    await unmount(tester);
  });
}
