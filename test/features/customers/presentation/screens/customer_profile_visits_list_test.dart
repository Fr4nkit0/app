import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/presentation/screens/customer_profile_screen.dart';
import 'package:app/features/history/domain/customer_history_failure.dart';
import 'package:app/features/history/domain/models/customer_history_progress.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/domain/usecases/download_customer_history.usecase.dart';
import 'package:app/features/history/presentation/providers/customer_history_download_provider.dart';
import 'package:app/features/history/presentation/providers/history_repository_provider.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/visits/presentation/widgets/previous_visit_section.dart';

import '../../../history/data/customer_history_fixture.dart';
import '../../../history/support/memory_customer_records.dart';

/// Lets the in-memory database answer; its queries run outside fake time.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// The server history download: [progressAnswer] for the newest page, and
/// older pages answered by [older] (a progress, a failure or a completer).
class _Download implements DownloadCustomerHistoryUseCase {
  _Download(this.progressAnswer);

  final CustomerHistoryProgress progressAnswer;
  final older = <Object>[];
  var olderRequests = 0;

  @override
  Future<CustomerHistoryProgress> progress(String customerId) async =>
      progressAnswer;

  @override
  Future<CustomerHistoryProgress> refreshNewest(String customerId) async =>
      progressAnswer;

  @override
  Future<CustomerHistoryProgress> downloadOlder(String customerId) async {
    olderRequests++;
    final next = older.isEmpty ? progressAnswer : older.removeAt(0);
    return switch (next) {
      final Completer<CustomerHistoryProgress> later => later.future,
      final CustomerHistoryProgress progress => progress,
      final Object failure => throw failure,
    };
  }
}

const _complete = CustomerHistoryProgress(fullyDownloaded: true);

CustomerRecord _visit(
  String stopId,
  DateTime date, {
  String? outcome,
  String? code,
  bool reschedules = false,
}) => CustomerRecord(
  id: 'visit-$stopId',
  type: CustomerRecordType.visit,
  date: date,
  stopId: stopId,
  outcomeName: outcome,
  outcomeCode: code,
  outcomeTriggersReschedule: reschedules,
);

CustomerRecord _sale(String stopId, DateTime date) => CustomerRecord(
  id: 'sale-$stopId',
  type: CustomerRecordType.sale,
  date: date,
  amount: 5200,
  visitId: stopId,
  saleItems: const [CustomerRecordItem(productName: 'Agua 20L', quantity: 1)],
);

/// S13: the profile's Visita tab lists every visit of the customer, newest
/// first, a page at a time, the first one expanded.
void main() {
  late AppDatabase db;
  final now = DateTime(2026, 12, 10, 12);
  final customer = Customer(
    id: 'cus-1',
    name: 'Ana Escudero',
    addresses: const [],
    preferences: const [],
  );

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await seedHistoryCatalogs(db);
  });
  tearDown(() => db.close());

  Future<void> pumpProfile(
    WidgetTester tester, {
    required List<CustomerRecord> records,
    required _Download download,
    List<RouteStop> stops = const [],
  }) async {
    tester.view.physicalSize = const Size(400, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          historyRepositoryProvider.overrideWithValue(
            MemoryCustomerRecords(records),
          ),
          downloadCustomerHistoryUseCaseProvider.overrideWithValue(download),
          routeAllStopsProvider.overrideWith((_) => Stream.value(stops)),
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

  Future<void> tapShowMore(WidgetTester tester) async {
    final button = find.text('Ver más');
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await settle(tester);
  }

  /// [count] visits, one a day back from 9/12.
  List<CustomerRecord> daily(int count) => [
    for (var i = 0; i < count; i++)
      _visit('stop-$i', DateTime(2026, 12, 9, 10).subtract(Duration(days: i))),
  ];

  testWidgets('Ana Escudero, rescheduled today: the reschedule original, '
      'then her earlier visits, newest first, the first expanded and '
      "today's pending stop left out", (tester) async {
    await pumpProfile(
      tester,
      download: _Download(_complete),
      stops: [
        RouteStop(
          id: 'stop-original',
          customer: customer,
          status: StopStatus.rescheduled,
          scheduledAt: DateTime(2026, 12, 10, 9),
        ),
        RouteStop(
          id: 'stop-new',
          customer: customer,
          status: StopStatus.pending,
          scheduledAt: DateTime(2026, 12, 10, 9),
          rescheduledFromStopId: 'stop-original',
        ),
      ],
      records: [
        _visit(
          'stop-original',
          DateTime(2026, 12, 10, 9, 30),
          outcome: 'Reprogramar',
          code: 'reschedule',
          reschedules: true,
        ),
        // A sale already made at the pending stop: not a visit yet.
        _sale('stop-new', DateTime(2026, 12, 10, 11)),
        _visit('stop-7', DateTime(2026, 12, 7, 11), outcome: 'Entregado'),
        _sale('stop-7', DateTime(2026, 12, 7, 11, 5)),
        _visit('stop-3', DateTime(2026, 12, 3, 10), outcome: 'Ausente'),
      ],
    );
    await openVisitTab(tester);

    expect(find.text('VISITAS'), findsOneWidget);
    expect(find.text('VISITA ANTERIOR'), findsNothing);
    expect(find.byType(PreviousVisitCard), findsNWidgets(3));
    final titles = [
      'Jueves 10/12 · hoy',
      'Lunes 7/12 · hace 3 días',
      'Jueves 3/12 · hace 7 días',
    ];
    final tops = [for (final t in titles) tester.getTopLeft(find.text(t)).dy];
    expect(tops, orderedEquals([...tops]..sort()));
    expect(find.text('Reprogramada'), findsOneWidget);
    // The first card is open; the 7/12 one, with its sale, is closed.
    expect(find.text('Sin ventas, cobros ni devoluciones.'), findsOneWidget);
    expect(find.text('Venta'), findsNothing);

    await tester.tap(find.text('Lunes 7/12 · hace 3 días'));
    await settle(tester);
    expect(find.text('Venta'), findsOneWidget);
    expect(find.text('Ver más'), findsNothing);
    await unmount(tester);
  });

  testWidgets('"Ver más" shows ten more visits at a time', (tester) async {
    await pumpProfile(
      tester,
      download: _Download(_complete),
      records: daily(15),
    );
    await openVisitTab(tester);

    expect(find.byType(PreviousVisitCard), findsNWidgets(10));
    expect(find.text('Ver más'), findsOneWidget);

    await tapShowMore(tester);

    expect(find.byType(PreviousVisitCard), findsNWidgets(15));
    expect(find.textContaining('25/11'), findsOneWidget);
    expect(find.text('Ver más'), findsNothing);
    await unmount(tester);
  });

  testWidgets('with every stored visit shown, "Ver más" downloads the next '
      'server page, with a loading row, then the error and "Reintentar"', (
    tester,
  ) async {
    final download = _Download(
      CustomerHistoryProgress(
        lastFetchedAt: now,
        nextBefore: '2026-11-01T00:00:00Z',
      ),
    );
    final later = Completer<CustomerHistoryProgress>();
    download.older
      ..add(later)
      ..add(const CustomerHistoryOffline());
    await pumpProfile(tester, download: download, records: daily(3));
    await openVisitTab(tester);

    expect(find.byType(PreviousVisitCard), findsNWidgets(3));
    await tapShowMore(tester);

    expect(download.olderRequests, 1);
    expect(find.text('Descargando historial…'), findsOneWidget);
    expect(find.text('Ver más'), findsNothing);

    later.completeError(StateError('boom'));
    await settle(tester);
    expect(find.text('Reintentar'), findsOneWidget);
    expect(find.byType(PreviousVisitCard), findsNWidgets(3));

    await tester.tap(find.text('Reintentar'));
    await settle(tester);
    expect(download.olderRequests, 2);
    expect(find.text(offlineHistoryMessage), findsOneWidget);
    await unmount(tester);
  });
}
