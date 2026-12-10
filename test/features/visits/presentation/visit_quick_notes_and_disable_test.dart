import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/presentation/providers/sale_repository_provider.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/visits/domain/models/visit_outcome.dart';
import 'package:app/features/visits/domain/models/visit_type.dart';
import 'package:app/features/visits/domain/reschedule_time.dart';
import 'package:app/features/visits/domain/usecases/complete_visit.usecase.dart';
import 'package:app/features/visits/presentation/providers/complete_visit_usecase_provider.dart';
import 'package:app/features/visits/presentation/providers/visit_repository_provider.dart';
import 'package:app/features/visits/presentation/providers/visit_session.dart';
import 'package:app/features/visits/presentation/screens/visit_screen.dart';
import 'no_history_download.dart';

/// S1 (visit notes quick messages) and S6 (customer number and "Dar de
/// baja" from the visit).

class _FakeCompleteVisit implements CompleteVisitUseCase {
  final calls = <({int? outcomeId, String? observations, StopStatus status})>[];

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
    calls.add((
      outcomeId: outcomeId,
      observations: observations,
      status: nextStatus,
    ));
  }
}

const _name = 'Kiosco Norte';
const _outcomeBlocked =
    'Dar de baja solo se puede sin elegir qué pasó en la visita.';
final _now = DateTime(2026, 12, 2, 10);

const _absent = VisitOutcome(
  id: 1,
  code: 'absent',
  name: 'Ausente',
  triggersReschedule: false,
);
const _refused = VisitOutcome(
  id: 2,
  code: 'refused',
  name: 'Sin pedido',
  triggersReschedule: false,
);
const _reschedule = VisitOutcome(
  id: 3,
  code: 'reschedule',
  name: 'Reprogramar',
  triggersReschedule: true,
);

final _stop = RouteStop(
  id: 's-1',
  customer: Customer(
    id: 'c-1',
    name: _name,
    number: 152,
    addresses: const [],
    preferences: const [],
  ),
  status: StopStatus.pending,
  scheduledAt: DateTime(2026, 12, 2, 9),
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

Future<_FakeCompleteVisit> _pumpVisit(
  WidgetTester tester, {
  List<Override> extra = const [],
  bool usesDatabase = false,
  List<Payment> payments = const [],
  List<ContainerMovement> movements = const [],
  List<Sale> sales = const [],
  double width = 400,
}) async {
  final fake = _FakeCompleteVisit();
  tester.view.physicalSize = Size(width, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        noHistoryDownload,
        clockProvider.overrideWithValue(() => _now),
        completeVisitUseCaseProvider.overrideWithValue(fake),
        routeStopByIdProvider('s-1').overrideWithValue(_stop),
        customerBalanceProvider('c-1').overrideWith((_) => Stream.value(0)),
        stopSalesProvider('s-1').overrideWith((_) => Stream.value(sales)),
        visitPaymentsProvider(
          's-1',
        ).overrideWith((_) => Stream.value(payments)),
        visitMovementsProvider('s-1').overrideWith((_) async => movements),
        visitOutcomesProvider.overrideWith(
          (_) => Stream.value(const [_absent, _refused, _reschedule]),
        ),
        ...extra,
      ],
      child: MaterialApp(
        theme: ThemeData(extensions: [MarilinTokens.light]),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const VisitScreen(stopId: 's-1'),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  if (usesDatabase) {
    await _settle(tester);
  } else {
    await tester.pumpAndSettle();
  }
  return fake;
}

Future<void> _selectOutcome(WidgetTester tester, String name) async {
  await tester.ensureVisible(find.text(name));
  await tester.pumpAndSettle();
  await tester.tap(find.text(name));
  await tester.pumpAndSettle();
}

Finder _chip(String label) => find.widgetWithText(ActionChip, label);

String _notes(WidgetTester tester) => tester
    .widget<TextField>(
      find.ancestor(
        of: find.textContaining('(opcional)'),
        matching: find.byType(TextField),
      ),
    )
    .controller!
    .text;

Future<void> _tapChip(WidgetTester tester, String label) async {
  await tester.ensureVisible(_chip(label));
  await tester.pumpAndSettle();
  await tester.tap(_chip(label));
  await tester.pump();
}

void main() {
  const absentNotes = ['No atendió', 'Timbre sin respuesta', 'Local cerrado'];
  const refusedNotes = [
    'Tiene agua',
    'No necesita esta semana',
    'Sin dinero hoy',
  ];
  const rescheduleNotes = ['Pidió que pase más tarde', 'Pidió otro día'];

  void expectOnly(List<String> shown) {
    for (final label in [...absentNotes, ...refusedNotes, ...rescheduleNotes]) {
      expect(
        _chip(label),
        shown.contains(label) ? findsOneWidget : findsNothing,
        reason: label,
      );
    }
  }

  group('S1 visit notes quick messages', () {
    testWidgets('no quick message before an outcome is chosen', (tester) async {
      await _pumpVisit(tester);
      await tester.tap(find.text('Solo visita'));
      await tester.pumpAndSettle();
      expectOnly(const []);
    });

    testWidgets('Ausente offers its messages', (tester) async {
      await _pumpVisit(tester);
      await _selectOutcome(tester, 'Ausente');
      expectOnly(absentNotes);
    });

    testWidgets('Sin pedido offers its messages', (tester) async {
      await _pumpVisit(tester);
      await _selectOutcome(tester, 'Sin pedido');
      expectOnly(refusedNotes);
    });

    testWidgets('Reprogramar offers its messages', (tester) async {
      await _pumpVisit(tester);
      await _selectOutcome(tester, 'Reprogramar');
      expectOnly(rescheduleNotes);
    });

    testWidgets('a message fills the notes and the next one is appended with '
        '". "', (tester) async {
      await _pumpVisit(tester);
      await _selectOutcome(tester, 'Ausente');

      await _tapChip(tester, 'No atendió');
      expect(_notes(tester), 'No atendió');

      await _tapChip(tester, 'Local cerrado');
      expect(_notes(tester), 'No atendió. Local cerrado');
    });

    testWidgets('closing sends the notes filled by a message (Cerrar visita '
        'unchanged)', (tester) async {
      final fake = await _pumpVisit(tester);
      await _selectOutcome(tester, 'Sin pedido');
      await _tapChip(tester, 'Tiene agua');

      await tester.tap(find.widgetWithText(FilledButton, 'Cerrar visita'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(fake.calls, [
        (outcomeId: 2, observations: 'Tiene agua', status: StopStatus.done),
      ]);
      expect(find.byType(VisitScreen), findsNothing);
      expect(find.text('Visita cerrada · $_name'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('S6 customer number and Dar de baja', () {
    testWidgets('the visit shows the customer number', (tester) async {
      await _pumpVisit(tester);
      expect(find.text('#152'), findsOneWidget);
    });

    late AppDatabase db;

    Future<CustomerTableData> customerRow() => (db.select(
      db.customerTable,
    )..where((t) => t.customerId.equals('c-1'))).getSingle();

    Future<_FakeCompleteVisit> pumpWithDatabase(
      WidgetTester tester, {
      bool reuseDatabase = false,
      List<Override> extra = const [],
      List<Payment> payments = const [],
      List<ContainerMovement> movements = const [],
      List<Sale> sales = const [],
      double width = 400,
    }) async {
      if (!reuseDatabase) db = AppDatabase(NativeDatabase.memory());
      await tester.runAsync(
        () => db
            .into(db.customerTable)
            .insert(
              CustomerTableCompanion.insert(
                customerId: const drift.Value('c-1'),
                name: _name,
              ),
            ),
      );
      return _pumpVisit(
        tester,
        usesDatabase: true,
        payments: payments,
        movements: movements,
        sales: sales,
        width: width,
        extra: [databaseProvider.overrideWithValue(db), ...extra],
      );
    }

    Future<void> dispose(WidgetTester tester) async {
      // Drift schedules a zero-duration timer when a watched query is
      // cancelled.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
      await tester.pump(const Duration(seconds: 5));
      await tester.runAsync(db.close);
    }

    Future<void> openDisable(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Más opciones'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dar de baja'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('with nothing chosen, Dar de baja confirms, closes the visit '
        'without an outcome, disables the customer and leaves the visit', (
      tester,
    ) async {
      final fake = await pumpWithDatabase(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Observaciones de la visita (opcional)'),
        'Deja de comprar',
      );

      await openDisable(tester);
      expect(find.text('¿Dar de baja a $_name?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Dar de baja'));
      await _settle(tester);

      expect(fake.calls, [
        (
          outcomeId: null,
          observations: 'Deja de comprar',
          status: StopStatus.done,
        ),
      ]);
      expect((await tester.runAsync(customerRow))!.enabled, isFalse);
      final queued = (await tester.runAsync(
        () => db.select(db.pendingChangeTable).get(),
      ))!;
      expect(queued, hasLength(1));
      expect(queued.single.entity, PendingEntity.customer.wireName);
      expect(queued.single.entityId, 'c-1');
      expect(queued.single.action, PendingAction.update.wireName);
      expect(find.byType(VisitScreen), findsNothing);
      expect(find.text('$_name dado de baja'), findsOneWidget);

      await dispose(tester);
    });

    const rentalWarning =
        'Tiene un alquiler activo: la baja no lo cierra. '
        'Retirá el equipo aparte.';

    testWidgets('S9 with an active rental the dialog warns the disable does '
        'not end it, and the rental stays active', (tester) async {
      db = AppDatabase(NativeDatabase.memory());
      await tester.runAsync(() async {
        await db
            .into(db.productTable)
            .insert(
              ProductTableCompanion.insert(
                productId: const drift.Value('p-disp'),
                name: 'Dispenser frío/calor',
                price: 5000,
              ),
            );
        await db
            .into(db.customerRentalTable)
            .insert(
              CustomerRentalTableCompanion.insert(
                rentalId: const drift.Value('rent-1'),
                customerId: 'c-1',
                productId: 'p-disp',
              ),
            );
      });
      final fake = await pumpWithDatabase(tester, reuseDatabase: true);

      await openDisable(tester);
      expect(find.textContaining(rentalWarning), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Dar de baja'));
      await _settle(tester);

      expect(fake.calls, hasLength(1));
      expect((await tester.runAsync(customerRow))!.enabled, isFalse);
      final rental = (await tester.runAsync(
        () => (db.select(
          db.customerRentalTable,
        )..where((t) => t.rentalId.equals('rent-1'))).getSingle(),
      ))!;
      expect(rental.enabled, isTrue);

      await dispose(tester);
    });

    testWidgets('S9 without an active rental the dialog does not warn', (
      tester,
    ) async {
      await pumpWithDatabase(tester);

      await openDisable(tester);
      expect(find.text('¿Dar de baja a $_name?'), findsOneWidget);
      expect(find.textContaining('alquiler activo'), findsNothing);

      await tester.tap(find.text('Cancelar'));
      await _settle(tester);
      await dispose(tester);
    });

    testWidgets('S9 when the active rentals cannot be read the dialog still '
        'shows without the warning and the disable goes on', (tester) async {
      final fake = await pumpWithDatabase(
        tester,
        extra: [
          customerActiveRentalsProvider('c-1').overrideWith(
            (_) => Stream<List<CustomerRental>>.error(StateError('db')),
          ),
        ],
      );

      await openDisable(tester);
      expect(find.text('¿Dar de baja a $_name?'), findsOneWidget);
      expect(find.textContaining('alquiler activo'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Dar de baja'));
      await _settle(tester);

      expect(fake.calls, hasLength(1));
      expect((await tester.runAsync(customerRow))!.enabled, isFalse);
      expect(find.text('$_name dado de baja'), findsOneWidget);

      await dispose(tester);
    });

    testWidgets('cancelling the dialog closes nothing and disables nothing', (
      tester,
    ) async {
      final fake = await pumpWithDatabase(tester);

      await openDisable(tester);
      await tester.tap(find.text('Cancelar'));
      await _settle(tester);

      expect(fake.calls, isEmpty);
      expect((await tester.runAsync(customerRow))!.enabled, isTrue);
      expect(
        await tester.runAsync(() => db.select(db.pendingChangeTable).get()),
        isEmpty,
      );
      expect(find.byType(VisitScreen), findsOneWidget);

      await dispose(tester);
    });

    testWidgets('with an outcome chosen it says why and asks nothing', (
      tester,
    ) async {
      final fake = await pumpWithDatabase(tester);
      await _selectOutcome(tester, 'Sin pedido');

      await openDisable(tester);

      expect(find.text(_outcomeBlocked), findsOneWidget);
      expect(find.text('¿Dar de baja a $_name?'), findsNothing);
      expect(fake.calls, isEmpty);
      expect((await tester.runAsync(customerRow))!.enabled, isTrue);
      expect(find.byType(VisitScreen), findsOneWidget);

      await dispose(tester);
    });

    group('T6 S5 debt blocks the disable (L8)', () {
      Future<void> giveDebt(int balance) => db
          .into(db.customerBalanceTable)
          .insert(
            CustomerBalanceTableCompanion.insert(
              customerId: 'c-1',
              currentBalance: drift.Value(balance),
            ),
          );

      Payment debtPayment(int amount) => Payment(
        id: 'pay-1',
        customerId: 'c-1',
        amount: amount,
        type: PaymentType.cash,
        createdAt: _now,
        visitId: 's-1',
      );

      // A recorded payment shows its "Sin enviar" badge next to "Anular
      // cobro", which the wide test font only fits on a wider screen.
      const paymentWidth = 600.0;

      Future<void> recordInDatabase(Payment payment) =>
          DriftPaymentRepository(db).recordPayment(payment);

      String debtReason(String amount) =>
          'No se puede dar de baja: tiene una deuda pendiente de $amount. '
          'Cobrala primero.';

      Future<void> expectNothingDisabled(
        WidgetTester tester,
        _FakeCompleteVisit fake,
      ) async {
        expect(find.text('¿Dar de baja a $_name?'), findsNothing);
        expect(fake.calls, isEmpty);
        expect((await tester.runAsync(customerRow))!.enabled, isTrue);
        final customerChanges = [
          for (final c in (await tester.runAsync(
            () => db.select(db.pendingChangeTable).get(),
          ))!)
            if (c.entity == PendingEntity.customer.wireName) c,
        ];
        expect(customerChanges, isEmpty);
        expect(find.byType(VisitScreen), findsOneWidget);
      }

      Future<void> confirmAndExpectDisabled(
        WidgetTester tester,
        _FakeCompleteVisit fake,
      ) async {
        expect(find.text('¿Dar de baja a $_name?'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Dar de baja'));
        await _settle(tester);
        expect(fake.calls, [
          (outcomeId: null, observations: null, status: StopStatus.done),
        ]);
        expect((await tester.runAsync(customerRow))!.enabled, isFalse);
        expect(find.byType(VisitScreen), findsNothing);
        expect(find.text('$_name dado de baja'), findsOneWidget);
      }

      testWidgets('a customer who owes money is not offered the confirmation: '
          'the reason shows and nothing is closed, disabled or queued', (
        tester,
      ) async {
        db = AppDatabase(NativeDatabase.memory());
        await tester.runAsync(() => giveDebt(1500));
        final fake = await pumpWithDatabase(tester, reuseDatabase: true);

        await openDisable(tester);

        expect(find.text(debtReason('\$1.500')), findsOneWidget);
        await expectNothingDisabled(tester, fake);

        await dispose(tester);
      });

      testWidgets('a customer with credit can be disabled', (tester) async {
        db = AppDatabase(NativeDatabase.memory());
        await tester.runAsync(() => giveDebt(-300));
        final fake = await pumpWithDatabase(tester, reuseDatabase: true);

        await openDisable(tester);
        await confirmAndExpectDisabled(tester, fake);

        await dispose(tester);
      });

      testWidgets('after collecting the whole debt in the visit (Cobrar) the '
          'customer can be disabled and the visit closes without an outcome', (
        tester,
      ) async {
        db = AppDatabase(NativeDatabase.memory());
        final payment = debtPayment(1500);
        await tester.runAsync(() async {
          await giveDebt(1500);
          await recordInDatabase(payment);
        });
        final fake = await pumpWithDatabase(
          tester,
          reuseDatabase: true,
          payments: [payment],
          width: paymentWidth,
        );

        await openDisable(tester);
        await confirmAndExpectDisabled(tester, fake);

        await dispose(tester);
      });

      testWidgets('after a partial payment the rest still blocks it', (
        tester,
      ) async {
        db = AppDatabase(NativeDatabase.memory());
        final payment = debtPayment(500);
        await tester.runAsync(() async {
          await giveDebt(1500);
          await recordInDatabase(payment);
        });
        final fake = await pumpWithDatabase(
          tester,
          reuseDatabase: true,
          payments: [payment],
          width: paymentWidth,
        );

        await openDisable(tester);

        expect(find.text(debtReason('\$1.000')), findsOneWidget);
        await expectNothingDisabled(tester, fake);

        await dispose(tester);
      });

      testWidgets('after a container return without debt the customer can be '
          'disabled', (tester) async {
        final fake = await pumpWithDatabase(
          tester,
          movements: [
            ContainerMovement(
              id: 'm-1',
              customerId: 'c-1',
              containerType: 'BIDON_20L',
              deliveredQuantity: 0,
              returnedQuantity: 2,
              createdAt: _now,
              visitId: 's-1',
            ),
          ],
        );

        await openDisable(tester);
        await confirmAndExpectDisabled(tester, fake);

        await dispose(tester);
      });

      testWidgets('a sale in the visit still blocks it', (tester) async {
        final fake = await pumpWithDatabase(
          tester,
          sales: [
            Sale(
              id: 'sale-1',
              customer: _stop.customer,
              items: const [],
              total: 1500,
              paymentMethod: PaymentMethod.cash,
              date: _now,
              visitId: 's-1',
            ),
          ],
        );

        await openDisable(tester);

        expect(
          find.text(
            'Dar de baja solo se puede en una visita sin venta ni entrega.',
          ),
          findsOneWidget,
        );
        await expectNothingDisabled(tester, fake);

        await dispose(tester);
      });
    });

    testWidgets('with Reprogramar chosen it says why and asks nothing', (
      tester,
    ) async {
      final fake = await pumpWithDatabase(tester);
      await _selectOutcome(tester, 'Reprogramar');

      await openDisable(tester);

      expect(find.text(_outcomeBlocked), findsOneWidget);
      expect(find.text('¿Dar de baja a $_name?'), findsNothing);
      expect(fake.calls, isEmpty);
      expect((await tester.runAsync(customerRow))!.enabled, isTrue);

      await dispose(tester);
    });
  });

  group('S6 Dar de baja rule (L7)', () {
    test('allowed only with nothing chosen and nothing delivered', () {
      expect(const VisitSessionState().disableBlocker, isNull);
      // Sale mode without a sale yet is still nothing chosen.
      expect(
        const VisitSessionState(isSaleSelected: true).disableBlocker,
        isNull,
      );
      // Payments and returns do not block it (T6 S5: the customer pays
      // and returns containers, then leaves; the debt rule is the use
      // case's).
      expect(
        const VisitSessionState(
          hasPayments: true,
          hasReturns: true,
        ).disableBlocker,
        isNull,
      );
    });

    test('a chosen outcome blocks it', () {
      expect(
        const VisitSessionState(selectedOutcome: _refused).disableBlocker,
        VisitDisableBlocker.outcome,
      );
    });

    test('a sale or a rental delivery blocks it', () {
      expect(
        const VisitSessionState(hasSales: true).disableBlocker,
        VisitDisableBlocker.delivery,
      );
      expect(
        const VisitSessionState(hasRentalDeliveries: true).disableBlocker,
        VisitDisableBlocker.delivery,
      );
    });
  });
}
