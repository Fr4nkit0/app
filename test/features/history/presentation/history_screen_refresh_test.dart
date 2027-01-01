import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/app.theme.dart';
import 'package:app/core/widgets/motion/appear.dart';
import 'package:app/features/history/domain/models/history_entry.dart';
import 'package:app/features/history/domain/models/history_entry_type.dart';
import 'package:app/features/history/presentation/providers/history_repository_provider.dart';
import 'package:app/features/history/presentation/providers/paginated_history_provider.dart';
import 'package:app/features/history/domain/models/day_activity.dart';
import 'package:app/features/history/presentation/providers/today_activity_provider.dart';
import 'package:app/features/history/presentation/providers/today_cash_provider.dart';
import 'package:app/features/history/presentation/screens/history_screen.dart';
import 'package:app/features/history/presentation/widgets/history_type_filter_bar.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/domain/models/sync_status.dart';
import 'package:app/features/sync/presentation/providers/sync_providers.dart';
import 'package:app/features/sync/sync_engine.dart';

import 'fake_history_repository.dart';

/// Engine whose cycle ends with [result] after [takes]; a lease held by
/// another isolate ends the same way, with the current status.
class _FakeEngine implements SyncEngine {
  _FakeEngine(this.result, {this.takes = const Duration(milliseconds: 300)});

  final SyncCycleResult result;
  final Duration takes;
  int cycles = 0;

  @override
  Future<SyncStatus> runCycle() async {
    cycles++;
    await Future<void>.delayed(takes);
    return SyncStatus(lastResult: result, pendingCount: 1);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _entry = HistoryEntry(
  id: 1,
  type: HistoryEntryType.sale,
  customerId: 'cus-1',
  customerName: 'Ana Gómez',
  date: DateTime(2026, 10, 19, 10, 15),
  amount: 4500,
  description: 'Venta',
  status: PendingStatus.pending,
);

void main() {
  Future<_FakeEngine> pumpHistory(
    WidgetTester tester,
    SyncCycleResult result, {
    Duration takes = const Duration(milliseconds: 300),
    Stream<List<HistoryEntry>> Function()? entries,
  }) async {
    final engine = _FakeEngine(result, takes: takes);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          historyRepositoryProvider.overrideWithValue(
            FakeHistoryRepository(entries ?? () => Stream.value([_entry])),
          ),
          syncStatusProvider.overrideWith(
            (ref) => Stream.value(const SyncStatus()),
          ),
          // The cash close shows under the Cobros filter: no real database.
          cashCollectedTodayProvider.overrideWith((ref) => Stream.value(0)),
          todayTransfersProvider.overrideWith((ref) => Stream.value(const [])),
          // Each other filter's summary (S8): no real database either.
          todaySalesProvider.overrideWith(
            (ref) => Stream.value(
              const DaySales(
                count: 3,
                total: 15000,
                collected: 10000,
                owed: 5000,
              ),
            ),
          ),
          todayVisitsProvider.overrideWith(
            (ref) => Stream.value(const DayVisits(total: 4, withSale: 3)),
          ),
          todayContainerMovementsProvider.overrideWith(
            (ref) => Stream.value(const [
              DayContainerFlow(
                code: 'B20',
                label: 'B20',
                delivered: 6,
                returned: 2,
              ),
            ]),
          ),
          containerTypesProvider.overrideWith(
            (ref) => Stream.value(const [
              ContainerType(id: 1, code: 'B20', label: 'Bidón 20L'),
            ]),
          ),
          syncRunningProvider.overrideWith((ref) => Stream.value(false)),
          syncEngineProvider.overrideWithValue(engine),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const HistoryScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    return engine;
  }

  testWidgets('shows a skeleton while the history loads (S3)', (tester) async {
    final pending = StreamController<List<HistoryEntry>>.broadcast();
    addTearDown(pending.close);
    await pumpHistory(
      tester,
      SyncCycleResult.success,
      entries: () => pending.stream,
    );

    expect(find.bySemanticsLabel('Cargando'), findsOneWidget);
    expect(find.text('Ana Gómez'), findsNothing);
  });

  testWidgets('entries enter the first time they show (S4)', (tester) async {
    await pumpHistory(tester, SyncCycleResult.success);
    double opacity() => tester
        .widget<FadeTransition>(
          find
              .descendant(
                of: find.ancestor(
                  of: find.text('Ana Gómez'),
                  matching: find.byType(Appear),
                ),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;

    expect(opacity(), lessThan(1));
    await tester.pump(const Duration(seconds: 1));
    expect(opacity(), 1);
  });

  final cases = {
    for (final r in SyncCycleResult.values)
      'a ${r.name} cycle': (r, const Duration(milliseconds: 300)),
    // A lease held elsewhere returns the current status at once.
    'a busy lease': (SyncCycleResult.offline, Duration.zero),
  };
  for (final MapEntry(key: name, value: (result, takes)) in cases.entries) {
    testWidgets('pull-to-refresh ends after $name', (tester) async {
      final engine = await pumpHistory(tester, result, takes: takes);
      expect(find.text('Ana Gómez'), findsOneWidget);

      await tester.fling(find.text('Ana Gómez'), const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(engine.cycles, 1);
      // The indicator finishes its hide animation.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(RefreshProgressIndicator), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Ana Gómez'), findsOneWidget);
    });
  }

  test('the list is back when Historial is opened again', () async {
    final container = ProviderContainer(
      overrides: [
        historyRepositoryProvider.overrideWithValue(
          FakeHistoryRepository(() => Stream.value([_entry])),
        ),
      ],
    );
    addTearDown(container.dispose);
    final first = container.listen(paginatedHistoryProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    first.close();
    await Future<void>.delayed(Duration.zero);

    final second = container.listen(paginatedHistoryProvider, (_, _) {});
    // The list arrives with the first emission of the new watch.
    await Future<void>.delayed(Duration.zero);
    final state = second.read();

    expect(state.isLoading, isFalse);
    expect(state.entries, [_entry]);
  });

  testWidgets('the cash close shows only under the Cobros filter', (
    tester,
  ) async {
    await pumpHistory(tester, SyncCycleResult.success);

    expect(find.text('Efectivo a rendir'), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byType(HistoryTypeFilterBar),
        matching: find.text('Cobros'),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Efectivo a rendir'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(HistoryTypeFilterBar),
        matching: find.text('Ventas'),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Efectivo a rendir'), findsNothing);
  });

  testWidgets('Ventas, Visitas and Entregas each show their own summary', (
    tester,
  ) async {
    await pumpHistory(tester, SyncCycleResult.success);

    Future<void> select(String filter) async {
      await tester.tap(
        find.descendant(
          of: find.byType(HistoryTypeFilterBar),
          matching: find.text(filter),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    const sales = ['Total vendido', 'Cobrado en el momento', 'Fiado'];
    const visits = ['Con venta', 'Sin venta'];
    const containers = ['Bidón 20L', 'Entregados', 'Devueltos'];
    void expectOnly(List<String> shown) {
      for (final label in [...sales, ...visits, ...containers]) {
        expect(
          find.text(label),
          shown.contains(label) ? findsOneWidget : findsNothing,
          reason: label,
        );
      }
    }

    expectOnly(const []);

    await select('Ventas');
    expectOnly(sales);
    expect(find.text('\$15.000'), findsOneWidget);
    expect(find.text('\$5.000'), findsOneWidget);

    await select('Visitas');
    expectOnly(visits);

    await select('Entregas');
    // The catalog labels arrive through one more provider.
    await tester.pump();
    expectOnly(containers);
    expect(find.text('6'), findsOneWidget);

    await select('Cobros');
    expectOnly(const []);
    expect(find.text('Efectivo a rendir'), findsOneWidget);
  });
}
