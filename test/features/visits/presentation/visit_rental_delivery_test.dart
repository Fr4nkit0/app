import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/history/presentation/providers/previous_visit_provider.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/rentals/data/repositories/drift_rental_delivery.repository.dart';
import 'package:app/features/rentals/data/repositories/product_credits.dart';
import 'package:app/features/rentals/domain/models/rental_delivery.dart';
import 'package:app/features/rentals/domain/usecases/cancel_rental_delivery.usecase.dart';
import 'package:app/features/rentals/domain/usecases/register_rental_delivery.usecase.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/presentation/providers/sale_repository_provider.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/visits/domain/models/visit_summary.dart';
import 'package:app/features/visits/domain/models/visit_type.dart';
import 'package:app/features/visits/domain/reschedule_time.dart';
import 'package:app/features/visits/domain/usecases/complete_visit.usecase.dart';
import 'package:app/features/visits/presentation/providers/complete_visit_usecase_provider.dart';
import 'package:app/features/visits/presentation/providers/visit_repository_provider.dart';
import 'package:app/features/visits/presentation/providers/visit_session.dart';
import 'package:app/features/visits/presentation/screens/visit_screen.dart';
import 'package:app/features/visits/presentation/widgets/visit_record_tile.dart';

import '../../../support/container_types.dart';
import '../../../support/real_fonts.dart';
import 'no_history_download.dart';

final _now = DateTime(2026, 11, 29, 12);
final _deliveredAt = DateTime(2026, 11, 29, 10);

final _customer = Customer(
  id: 'c-1',
  name: 'Tolaba',
  addresses: const [],
  preferences: const [],
);

RouteStop _stop(StopStatus status) => RouteStop(
  id: 's-1',
  customer: _customer,
  status: status,
  scheduledAt: DateTime(2026, 11, 29, 9),
  visit: status == StopStatus.pending
      ? null
      : VisitSummary(visitId: 'v-1', arrivedAt: _deliveredAt),
);

/// Lets the in-memory database answer; its queries run outside fake time.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}

class _FakeCompleteVisit implements CompleteVisitUseCase {
  final calls = <({VisitType type, StopStatus status, int? outcomeId})>[];

  @override
  Future<void> execute({
    required String stopId,
    required String customerId,
    required VisitType visitType,
    required StopStatus nextStatus,
    int? outcomeId,
    String? observations,
    DateTime? rescheduleAt,
    DayReschedule? rescheduleToDay,
    bool rescheduleToday = false,
  }) async {
    calls.add((type: visitType, status: nextStatus, outcomeId: outcomeId));
  }
}

/// The rental deliveries of a visit in its REGISTRO, read from the database
/// (S8).
void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-1'),
            name: 'Tolaba',
            serverId: const drift.Value(10),
          ),
        );
    for (final (id, name) in [('water', 'Bidón 20L'), ('soda', 'Soda 2L')]) {
      await db
          .into(db.productTable)
          .insert(
            ProductTableCompanion.insert(
              productId: drift.Value(id),
              name: name,
              price: 6500,
              stock: const drift.Value(10),
            ),
          );
      await ProductCredits(db).post('c-1', id, 6);
    }
  });
  tearDown(() => db.close());

  Future<void> deliver(
    String id, {
    String? visitId = 's-1',
    List<RentalDeliveryLine> lines = const [
      RentalDeliveryLine(productId: 'water', quantity: 2),
      RentalDeliveryLine(productId: 'soda', quantity: 1),
    ],
  }) =>
      RegisterRentalDeliveryUseCase(
        repository: DriftRentalDeliveryRepository(db),
        inventory: DriftInventoryRepository(db),
        transaction: driftTransactionRunner(db),
      ).execute(
        RentalDelivery(
          id: id,
          customerId: 'c-1',
          date: _deliveredAt,
          visitId: visitId,
          lines: lines,
        ),
      );

  Future<void> cancel(String id) => CancelRentalDeliveryUseCase(
    repository: DriftRentalDeliveryRepository(db),
    inventory: DriftInventoryRepository(db),
    transaction: driftTransactionRunner(db),
    now: () => _now,
  ).execute(id);

  Future<void> reject(String id) =>
      (db.update(db.pendingChangeTable)..where(
            (t) =>
                t.entity.equals(PendingEntity.rentalDelivery.wireName) &
                t.entityId.equals(id),
          ))
          .write(
            PendingChangeTableCompanion(
              status: drift.Value(PendingStatus.rejected.wireName),
              rejectionReason: const drift.Value(
                'El cliente está deshabilitado.',
              ),
            ),
          );

  List<Override> visitOverrides(
    StopStatus status, {
    bool deliveriesEnabled = true,
  }) => [
    noHistoryDownload,
    databaseProvider.overrideWithValue(db),
    rentalDeliveriesEnabledProvider.overrideWithValue(deliveriesEnabled),
    clockProvider.overrideWithValue(() => _now),
    routeStopByIdProvider('s-1').overrideWithValue(_stop(status)),
    customerBalanceProvider('c-1').overrideWith((_) => Stream.value(0)),
    stopSalesProvider('s-1').overrideWith((_) => Stream.value(const <Sale>[])),
    visitPaymentsProvider(
      's-1',
    ).overrideWith((_) => Stream.value(const <Payment>[])),
    visitMovementsProvider('s-1').overrideWith((_) async => []),
    customerContainerBalancesProvider(
      'c-1',
    ).overrideWith((_) => Stream.value([])),
    containerTypesProvider.overrideWith(
      (_) => Stream.value(catalogContainerTypes),
    ),
    visitOutcomesProvider.overrideWith((_) => Stream.value(const [])),
    // The other visit's delivery would show in VISITA ANTERIOR; these tests
    // look at this visit's REGISTRO only.
    previousVisitProvider.overrideWith((_, _) => Stream.value(null)),
  ];

  Future<void> pumpVisit(
    WidgetTester tester, {
    StopStatus status = StopStatus.done,
    bool deliveriesEnabled = true,
  }) async {
    // The sync badge and the cancel action share one line, measured with
    // the phone's font.
    expect(
      await loadRealFonts(),
      isTrue,
      reason: 'Roboto was not found in the Flutter SDK cache',
    );
    tester.view.physicalSize = const Size(400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: visitOverrides(status, deliveriesEnabled: deliveriesEnabled),
        child: MaterialApp(
          theme: ThemeData(extensions: [MarilinTokens.light]),
          home: const VisitScreen(stopId: 's-1'),
        ),
      ),
    );
    await _settle(tester);
  }

  // Drift schedules a zero-duration timer when a watched query is cancelled.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  final title = find.text('Entrega de alquiler');
  final cancelAction = find.text('Anular entrega');
  Finder inDelivery(Finder finder) => find.descendant(
    of: find.ancestor(of: title, matching: find.byType(VisitRecordTile)),
    matching: finder,
  );

  testWidgets('a rental delivery of the visit is listed with its lines, no '
      'amount and no payment method', (tester) async {
    await tester.runAsync(() => deliver('d-1'));
    await pumpVisit(tester);

    expect(find.text('REGISTRO'), findsOneWidget);
    expect(title, findsOneWidget);
    expect(find.text('2 × Bidón 20L\n1 × Soda 2L'), findsOneWidget);
    expect(inDelivery(find.textContaining(r'$')), findsNothing);
    expect(find.text('EFECTIVO'), findsNothing);
    expect(inDelivery(find.text('Sin enviar')), findsOneWidget);
    expect(cancelAction, findsOneWidget);
    await unmount(tester);
  });

  testWidgets('deliveries of another visit or off route are not listed', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await deliver('d-1');
      await deliver(
        'd-2',
        visitId: 's-2',
        lines: const [RentalDeliveryLine(productId: 'water', quantity: 3)],
      );
      await deliver(
        'd-3',
        visitId: null,
        lines: const [RentalDeliveryLine(productId: 'soda', quantity: 4)],
      );
    });
    await pumpVisit(tester);

    expect(title, findsOneWidget);
    expect(find.textContaining('3 × Bidón 20L'), findsNothing);
    expect(find.textContaining('4 × Soda 2L'), findsNothing);
    await unmount(tester);
  });

  testWidgets('"Anular entrega" asks first, cancels the delivery, queues '
      'the cancellation and shows it as cancelled', (tester) async {
    await tester.runAsync(() => deliver('d-1'));
    await pumpVisit(tester);

    await tester.tap(cancelAction);
    await tester.pumpAndSettle();
    expect(find.text('¿Anular la entrega?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Anular'));
    await _settle(tester);

    final (row, cancellations) = (await tester.runAsync(
      () async => (
        await (db.select(
          db.rentalDeliveryTable,
        )..where((t) => t.rentalDeliveryId.equals('d-1'))).getSingle(),
        await (db.select(db.pendingChangeTable)..where(
              (t) => t.entity.equals(
                PendingEntity.rentalDeliveryCancellation.wireName,
              ),
            ))
            .get(),
      ),
    ))!;
    expect(row.cancelledAt, _now);
    expect(cancellations.map((c) => c.entityId), ['d-1']);
    expect(title, findsOneWidget);
    expect(inDelivery(find.text('Anulada')), findsOneWidget);
    expect(cancelAction, findsNothing);
    await unmount(tester);
  });

  testWidgets('a cancelled delivery shows as cancelled and offers nothing', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await deliver('d-1');
      await cancel('d-1');
    });
    await pumpVisit(tester);

    expect(title, findsOneWidget);
    expect(inDelivery(find.text('Anulada')), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.text('2 × Bidón 20L\n1 × Soda 2L'))
          .style
          ?.decoration,
      TextDecoration.lineThrough,
    );
    expect(cancelAction, findsNothing);
    await unmount(tester);
  });

  testWidgets('a delivery the server rejected offers no cancellation', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await deliver('d-1');
      await reject('d-1');
    });
    await pumpVisit(tester);

    expect(title, findsOneWidget);
    expect(inDelivery(find.text('Rechazado')), findsOneWidget);
    expect(cancelAction, findsNothing);
    await unmount(tester);
  });

  testWidgets('with RENTAL_DELIVERIES off the visit lists no delivery', (
    tester,
  ) async {
    await tester.runAsync(() => deliver('d-1'));
    await pumpVisit(tester, deliveriesEnabled: false);

    expect(title, findsNothing);
    expect(find.text('REGISTRO'), findsNothing);
    await unmount(tester);
  });

  testWidgets('an open visit with only a rental delivery lists it and '
      'closes without an outcome', (tester) async {
    await tester.runAsync(() => deliver('d-1'));
    await pumpVisit(tester, status: StopStatus.pending);

    expect(title, findsOneWidget);
    expect(find.text('Venta o visita sin entrega'), findsNothing);
    expect(find.text('Cerrar visita'), findsOneWidget);
    await unmount(tester);
  });

  group('activity of the visit session', () {
    Future<ProviderContainer> start(_FakeCompleteVisit useCase) async {
      final container = ProviderContainer(
        overrides: [
          ...visitOverrides(StopStatus.pending),
          completeVisitUseCaseProvider.overrideWithValue(useCase),
        ],
      );
      addTearDown(container.dispose);
      container.listen(visitSessionProvider('s-1'), (_, _) {});
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      return container;
    }

    test('a rental delivery alone lets the visit close as delivered, with '
        'no outcome', () async {
      await deliver('d-1');
      final useCase = _FakeCompleteVisit();
      final container = await start(useCase);

      expect(container.read(visitSessionProvider('s-1')).canClose, isTrue);
      final result = await container
          .read(visitSessionProvider('s-1').notifier)
          .close();

      expect(result, isA<VisitClosed>());
      expect(useCase.calls, [
        (type: VisitType.sale, status: StopStatus.done, outcomeId: null),
      ]);
    });

    test('a cancelled rental delivery is no activity', () async {
      await deliver('d-1');
      await cancel('d-1');
      final container = await start(_FakeCompleteVisit());

      expect(container.read(visitSessionProvider('s-1')).canClose, isFalse);
    });
  });
}
