import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/visits/domain/reschedule_time.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/core/theme/marilin_motion.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/route/data/repositories/route.repository.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/route/presentation/screens/route_reorder_screen.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/route/presentation/widgets/lifted_drag_proxy.dart';

RouteStop _stop(
  String id, {
  StopStatus status = StopStatus.pending,
  int? routeNumber,
}) => RouteStop(
  id: id,
  customer: Customer(
    id: 'cust-$id',
    name: 'Cliente $id',
    addresses: const [],
    preferences: const [],
  ),
  status: status,
  scheduledAt: DateTime(2026, 11, 25, 9),
  hasScheduledTime: true,
  routeNumber: routeNumber,
);

class _FakeRouteRepository implements RouteRepository {
  _FakeRouteRepository(this.stops);

  final List<RouteStop> stops;

  /// Each saved order as its ids joined, then whether it also applies to
  /// the coming same weekdays.
  final List<(String, bool)> reorders = [];

  @override
  Stream<List<RouteStop>> watchDayStops() => Stream.value(stops);

  @override
  Future<void> reorderDayStops(
    List<String> orderedStopIds, {
    bool applyToTemplate = false,
  }) async => reorders.add((orderedStopIds.join(','), applyToTemplate));

  @override
  Future<void> markStop(String id, StopStatus status) =>
      throw UnimplementedError();

  @override
  Future<String> rescheduleStop(String stopId, DateTime? at) =>
      throw UnimplementedError();

  @override
  Future<String> rescheduleStopToDay(String stopId, DayReschedule to) =>
      throw UnimplementedError();
}

void main() {
  Future<_FakeRouteRepository> pumpScreen(
    WidgetTester tester, {
    List<RouteStop>? stops,
    Size surfaceSize = const Size(360, 800),
  }) async {
    // The surface size wins over tester.view.physicalSize: a test needing a
    // taller screen passes it here.
    await tester.binding.setSurfaceSize(surfaceSize);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _FakeRouteRepository(
      stops ??
          [
            _stop('A'),
            _stop('B'),
            _stop('C'),
            _stop('D', status: StopStatus.done),
          ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          routeRepositoryProvider.overrideWithValue(repository),
          transactionRunnerProvider.overrideWithValue(
            <T>(Future<T> Function() action) => action(),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const RouteReorderScreen(),
                    ),
                  ),
                  child: const Text('abrir'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    return repository;
  }

  testWidgets('lists the whole route in order, the closed stops without a '
      'handle (S1)', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Ordenar paradas'), findsOneWidget);
    expect(find.text('Cliente A'), findsOneWidget);
    expect(find.text('Cliente C'), findsOneWidget);
    expect(find.text('Cliente D'), findsOneWidget);
    expect(find.byKey(const ValueKey('reorder-handle-A')), findsOneWidget);
    expect(find.byKey(const ValueKey('reorder-handle-D')), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Guardar'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('saves the dragged order, the closed stops after it, and goes '
      'back', (tester) async {
    final repository = await pumpScreen(tester);

    await tester.drag(
      find.byKey(const ValueKey('reorder-handle-A')),
      const Offset(0, 110),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Solo hoy'));
    await tester.pumpAndSettle();

    expect(repository.reorders, [('B,A,C,D', false)]);
    expect(find.text('Ordenar paradas'), findsNothing);
    expect(find.text('abrir'), findsOneWidget);
  });
  testWidgets('going back after a drag asks before discarding the order', (
    tester,
  ) async {
    final repository = await pumpScreen(tester);

    await tester.drag(
      find.byKey(const ValueKey('reorder-handle-A')),
      const Offset(0, 110),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(find.text('¿Descartar el nuevo orden?'), findsOneWidget);
    await tester.tap(find.text('Seguir ordenando'));
    await tester.pumpAndSettle();
    expect(find.text('Ordenar paradas'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Descartar'));
    await tester.pumpAndSettle();

    expect(repository.reorders, isEmpty);
    expect(find.text('abrir'), findsOneWidget);
  });

  testWidgets('saving asks whether the order is also for the coming same '
      'weekdays and sends the choice', (tester) async {
    final repository = await pumpScreen(tester);

    await tester.drag(
      find.byKey(const ValueKey('reorder-handle-A')),
      const Offset(0, 110),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.pumpAndSettle();

    // The stops are of Wednesday 2026-11-25.
    expect(find.text('Solo hoy'), findsOneWidget);
    await tester.tap(find.text('Hoy y los próximos miércoles'));
    await tester.pumpAndSettle();

    expect(repository.reorders, [('B,A,C,D', true)]);
    expect(find.text('abrir'), findsOneWidget);
  });

  testWidgets('closing the choice without picking keeps the screen and saves '
      'nothing', (tester) async {
    final repository = await pumpScreen(tester);

    await tester.drag(
      find.byKey(const ValueKey('reorder-handle-A')),
      const Offset(0, 110),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(repository.reorders, isEmpty);
    expect(find.text('Ordenar paradas'), findsOneWidget);
  });

  testWidgets('while the stops load it shows a skeleton, not a spinner '
      '(S3)', (tester) async {
    final never = StreamController<List<RouteStop>>();
    addTearDown(never.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [routeAllStopsProvider.overrideWith((ref) => never.stream)],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const RouteReorderScreen(),
        ),
      ),
    );
    await tester.pump();

    expect(find.bySemanticsLabel('Cargando'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('the dragged stop lifts with a haptic tick and its order is '
      'still saved (S2)', (tester) async {
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final repository = await pumpScreen(tester);
    expect(find.byType(LiftedDragProxy), findsNothing);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('reorder-handle-A'))),
    );
    await tester.pump();
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    await tester.pump(MarilinMotion.long);

    final proxy = find.byType(LiftedDragProxy);
    expect(proxy, findsOneWidget);
    expect(
      find.descendant(of: proxy, matching: find.text('Cliente A')),
      findsOneWidget,
    );
    final scale = tester
        .widget<Transform>(
          find.descendant(of: proxy, matching: find.byType(Transform)).first,
        )
        .transform
        .getMaxScaleOnAxis();
    expect(scale, closeTo(MarilinMotion.liftedScale, 1e-6));
    final shadow = tester.widget<PhysicalModel>(
      find.descendant(of: proxy, matching: find.byType(PhysicalModel)),
    );
    expect(shadow.elevation, greaterThan(0));
    // The shadow is cast by an opaque shape: a transparent occluder's shadow
    // is unreliable on Android (Impeller).
    expect(shadow.color.a, 1);
    expect(shadow.color, tester.element(proxy).marilin.surface);
    expect(haptics, ['HapticFeedbackType.selectionClick']);

    await gesture.moveBy(const Offset(0, 90));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(LiftedDragProxy), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Solo hoy'));
    await tester.pumpAndSettle();
    expect(repository.reorders, [('B,A,C,D', false)]);
  });

  /// The number badge of each listed stop, top to bottom.
  List<String> badges(WidgetTester tester, List<String> ids) => [
    for (final id in ids)
      tester.widget<Text>(find.byKey(ValueKey('reorder-number-$id'))).data!,
  ];

  /// The listed stop ids, top to bottom.
  List<String> listedOrder(WidgetTester tester) {
    final names = tester
        .widgetList<Text>(find.textContaining('Cliente '))
        .map((t) => t.data!)
        .toList();
    return [for (final n in names) n.substring('Cliente '.length)];
  }

  group('route numbers (S4)', () {
    List<RouteStop> afterTenVisits() => [
      _stop('K', routeNumber: 11),
      _stop('L', routeNumber: 12),
      _stop('M', routeNumber: 13),
      for (var i = 1; i <= 10; i++)
        _stop('V$i', status: StopStatus.done, routeNumber: i),
    ];

    final visited = [for (var i = 1; i <= 10; i++) 'V$i'];
    // The ten visited stops list first, in route order (S1): a tall screen
    // keeps the whole route built.
    const tall = Size(360, 2400);

    testWidgets('after 10 visits the pending stops show 11, 12, 13 and the '
        'screen says the visited keep their number', (tester) async {
      await pumpScreen(tester, stops: afterTenVisits(), surfaceSize: tall);

      expect(listedOrder(tester), [...visited, 'K', 'L', 'M']);
      expect(badges(tester, [...visited, 'K', 'L', 'M']), [
        for (var i = 1; i <= 13; i++) '$i',
      ]);
      expect(
        find.textContaining('Las visitadas conservan su número'),
        findsOneWidget,
      );
    });

    testWidgets('dragging keeps the numbers 11, 12, 13 in place and saves '
        'the new pending order before the visited', (tester) async {
      final repository = await pumpScreen(
        tester,
        stops: afterTenVisits(),
        surfaceSize: tall,
      );

      await tester.drag(
        find.byKey(const ValueKey('reorder-handle-K')),
        const Offset(0, 110),
      );
      await tester.pumpAndSettle();

      expect(listedOrder(tester), [...visited, 'L', 'K', 'M']);
      expect(badges(tester, [...visited, 'L', 'K', 'M']), [
        for (var i = 1; i <= 13; i++) '$i',
      ]);

      await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Solo hoy'));
      await tester.pumpAndSettle();

      expect(repository.reorders, [
        (['L', 'K', 'M', ...visited].join(','), false),
      ]);
    });

    testWidgets('with 1 and 3 visited the pending reuse 2, 4 and 5', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        stops: [
          _stop('B', routeNumber: 2),
          _stop('D', routeNumber: 4),
          _stop('E', routeNumber: 5),
          _stop('A', status: StopStatus.done, routeNumber: 1),
          _stop('C', status: StopStatus.done, routeNumber: 3),
        ],
      );

      expect(badges(tester, ['B', 'D', 'E']), ['2', '4', '5']);

      await tester.drag(
        find.byKey(const ValueKey('reorder-handle-E')),
        const Offset(0, -110),
      );
      await tester.pumpAndSettle();

      expect(badges(tester, ['B', 'E', 'D']), ['2', '4', '5']);
    });

    testWidgets('without visited stops it numbers from 1 and shows no '
        'visited copy', (tester) async {
      await pumpScreen(
        tester,
        stops: [_stop('A', routeNumber: 1), _stop('B', routeNumber: 2)],
      );

      expect(badges(tester, ['A', 'B']), ['1', '2']);
      expect(
        find.textContaining('Las visitadas conservan su número'),
        findsNothing,
      );
    });
  });

  group('closed stops fixed in place (S1)', () {
    // Route order: 1 and 3 already visited, 2, 4 and 5 pending.
    List<RouteStop> interleaved() => [
      _stop('A', status: StopStatus.done, routeNumber: 1),
      _stop('B', routeNumber: 2),
      _stop('C', status: StopStatus.absent, routeNumber: 3),
      _stop('D', routeNumber: 4),
      _stop('E', routeNumber: 5),
    ];

    testWidgets('lists every stop in route order with its own number and '
        'only the pending ones have a handle', (tester) async {
      await pumpScreen(tester, stops: interleaved());

      expect(listedOrder(tester), ['A', 'B', 'C', 'D', 'E']);
      expect(badges(tester, ['A', 'B', 'C', 'D', 'E']), [
        '1',
        '2',
        '3',
        '4',
        '5',
      ]);
      for (final id in ['A', 'C']) {
        expect(find.byKey(ValueKey('reorder-handle-$id')), findsNothing);
      }
      for (final id in ['B', 'D', 'E']) {
        expect(find.byKey(ValueKey('reorder-handle-$id')), findsOneWidget);
      }
      expect(
        find.textContaining('Las visitadas conservan su número'),
        findsOneWidget,
      );
    });

    testWidgets('closed stops go back to their place when the list arrives '
        'pending-first, as the repository emits it', (tester) async {
      final routeOrder = interleaved();
      await pumpScreen(
        tester,
        stops: [
          ...routeOrder.where((s) => s.status == StopStatus.pending),
          ...routeOrder.where((s) => s.status != StopStatus.pending),
        ],
      );

      expect(listedOrder(tester), ['A', 'B', 'C', 'D', 'E']);
      expect(badges(tester, ['A', 'B', 'C', 'D', 'E']), [
        '1',
        '2',
        '3',
        '4',
        '5',
      ]);
    });

    testWidgets('a pending stop arriving after the closed ones (a pending '
        'reschedule, L13) leaves nothing to save until a drag', (tester) async {
      await pumpScreen(
        tester,
        stops: [
          _stop('B', routeNumber: 2),
          _stop('D', routeNumber: 4),
          _stop('A', status: StopStatus.done, routeNumber: 1),
          _stop('C', routeNumber: 3),
        ],
      );

      expect(listedOrder(tester), ['A', 'B', 'C', 'D']);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Guardar'))
            .onPressed,
        isNull,
      );
    });

    testWidgets('a closed stop cannot be dragged', (tester) async {
      final repository = await pumpScreen(tester, stops: interleaved());

      await tester.drag(find.text('Cliente A'), const Offset(0, 110));
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Cliente C')),
      );
      await tester.pump(const Duration(seconds: 1));
      await gesture.moveBy(const Offset(0, 110));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(listedOrder(tester), ['A', 'B', 'C', 'D', 'E']);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Guardar'))
            .onPressed,
        isNull,
      );
      expect(repository.reorders, isEmpty);
    });

    testWidgets('dragging a pending stop up past a closed one reorders only '
        'the pending and the closed keep their place', (tester) async {
      final repository = await pumpScreen(tester, stops: interleaved());

      await tester.drag(
        find.byKey(const ValueKey('reorder-handle-E')),
        const Offset(0, -110),
      );
      await tester.pumpAndSettle();

      expect(listedOrder(tester), ['A', 'B', 'C', 'E', 'D']);
      expect(badges(tester, ['A', 'B', 'C', 'E', 'D']), [
        '1',
        '2',
        '3',
        '4',
        '5',
      ]);

      await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Solo hoy'));
      await tester.pumpAndSettle();

      expect(repository.reorders, [('B,E,D,A,C', false)]);
    });

    testWidgets('a pending stop dropped between closed stops lands by its '
        'order among the pending', (tester) async {
      // 2 and 3 closed next to each other, 1, 4 and 5 pending.
      final repository = await pumpScreen(
        tester,
        stops: [
          _stop('P1', routeNumber: 1),
          _stop('C2', status: StopStatus.done, routeNumber: 2),
          _stop('C3', status: StopStatus.absent, routeNumber: 3),
          _stop('P4', routeNumber: 4),
          _stop('P5', routeNumber: 5),
        ],
      );
      final step =
          tester.getCenter(find.text('Cliente C3')).dy -
          tester.getCenter(find.text('Cliente C2')).dy;

      // P5 is dropped between C2 and C3: among the pending it now goes
      // before P4, so it takes 4 and the closed stay where they were.
      await tester.drag(
        find.byKey(const ValueKey('reorder-handle-P5')),
        Offset(0, -step * 1.6),
      );
      await tester.pumpAndSettle();

      expect(listedOrder(tester), ['P1', 'C2', 'C3', 'P5', 'P4']);
      expect(badges(tester, ['P1', 'C2', 'C3', 'P5', 'P4']), [
        '1',
        '2',
        '3',
        '4',
        '5',
      ]);

      await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Solo hoy'));
      await tester.pumpAndSettle();

      expect(repository.reorders, [('P1,P5,P4,C2,C3', false)]);
    });
  });
}
