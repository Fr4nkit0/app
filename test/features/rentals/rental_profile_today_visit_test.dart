import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/balance_corrections/presentation/widgets/balance_correction_sheet.dart';
import 'package:app/features/customers/presentation/screens/customer_profile_screen.dart';
import 'package:app/features/inventory/data/repositories/custody.dart';
import 'package:app/features/rentals/presentation/widgets/change_rental_quantity_sheet.dart';
import 'package:app/features/rentals/presentation/widgets/end_rental_sheet.dart';
import 'package:app/features/rentals/presentation/widgets/start_rental_sheet.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/push/customer_rental_ending_pusher.dart';
import 'package:app/features/sync/push/customer_rental_quantity_change_pusher.dart';
import 'package:app/features/sync/push/customer_rental_start_pusher.dart';
import 'package:app/features/sync/push/entity_pusher.dart';
import 'package:app/features/visits/data/repositories/drift_visit.repository.dart';

/// Rental actions made from the customer's profile (S16) are linked to the
/// customer's visit of today when the device has one; otherwise they go
/// without a visit.
void main() {
  late AppDatabase db;
  final now = DateTime(2026, 11, 30, 10, 30);
  const dispenser = 'FRIO_Y_CALOR';

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    for (final (id, name, serverId) in [
      ('cust-1', 'Sanatorio', 10),
      ('cust-2', 'Kiosco', 11),
    ]) {
      await db
          .into(db.customerTable)
          .insert(
            CustomerTableCompanion.insert(
              customerId: drift.Value(id),
              name: name,
              serverId: drift.Value(serverId),
            ),
          );
    }
    for (final (id, code) in [(1, 'BIDON_20L'), (5, dispenser)]) {
      await db
          .into(db.containerTypeTable)
          .insert(
            ContainerTypeTableCompanion.insert(id: drift.Value(id), code: code),
          );
    }
    for (final (id, name, serverId, rental, type, price) in [
      ('water', 'Bidón 20L', 1, false, 1, 6500),
      ('rental', 'Alquiler', 3, true, 5, 43000),
    ]) {
      await db
          .into(db.productTable)
          .insert(
            ProductTableCompanion.insert(
              productId: drift.Value(id),
              name: name,
              price: price,
              stock: const drift.Value(50),
              isRental: drift.Value(rental),
              containerTypeId: drift.Value(type),
              serverId: drift.Value(serverId),
            ),
          );
    }
    await db
        .into(db.productInclusionTable)
        .insert(
          ProductInclusionTableCompanion.insert(
            productId: 'rental',
            includedProductId: 'water',
            quantity: 4,
            serverId: const drift.Value(50),
          ),
        );
    for (final (id, date, serverId) in [
      ('r-today', '2026-11-30', 40),
      ('r-yesterday', '2026-11-29', 39),
    ]) {
      await db
          .into(db.routeTable)
          .insert(
            RouteTableCompanion.insert(
              routeId: drift.Value(id),
              route_date: date,
              serverId: drift.Value(serverId),
            ),
          );
    }
    // Dispensers on today's truck: a start or raise that delivers one needs
    // it there (field test 5, S12).
    await db
        .into(db.routeContainerLoadTable)
        .insert(
          RouteContainerLoadTableCompanion.insert(
            id: const drift.Value(1),
            routeId: 'r-today',
            containerType: dispenser,
            quantity: 5,
            type: 'load',
            loadedAt: now,
          ),
        );
  });
  tearDown(() => db.close());

  /// A stop of [customerId] on [routeId], visited (and closed) when
  /// [visitServerId] is given.
  Future<void> stop(
    String stopId, {
    required String customerId,
    required String routeId,
    int? visitServerId,
    DateTime? arrivedAt,
  }) async {
    await db
        .into(db.routeStopTable)
        .insert(
          RouteStopTableCompanion.insert(
            routeStopId: drift.Value(stopId),
            routeId: routeId,
            customerId: customerId,
            sequence: 1,
            scheduledAt: arrivedAt ?? now,
            status: drift.Value(visitServerId == null ? 'pending' : 'visited'),
          ),
        );
    if (visitServerId == null) return;
    await db
        .into(db.visitTable)
        .insert(
          VisitTableCompanion.insert(
            visitId: drift.Value('visit-$stopId'),
            routeStopId: stopId,
            customerId: customerId,
            visitType: 'delivery',
            arrived_at: arrivedAt ?? now,
            serverId: drift.Value(visitServerId),
          ),
        );
  }

  Future<void> todayVisitOfTheCustomer() => stop(
    'stop-today',
    customerId: 'cust-1',
    routeId: 'r-today',
    visitServerId: 77,
  );

  Future<void> todayVisitOfAnotherCustomer() => stop(
    'stop-other',
    customerId: 'cust-2',
    routeId: 'r-today',
    visitServerId: 78,
  );

  Future<void> yesterdayVisitOfTheCustomer() => stop(
    'stop-yesterday',
    customerId: 'cust-1',
    routeId: 'r-yesterday',
    visitServerId: 76,
    arrivedAt: now.subtract(const Duration(days: 1)),
  );

  Future<void> activeRental({int quantity = 1}) async {
    await db
        .into(db.customerRentalTable)
        .insert(
          CustomerRentalTableCompanion.insert(
            rentalId: const drift.Value('rent-1'),
            customerId: 'cust-1',
            productId: 'rental',
            startedOn: const drift.Value('2026-11-05'),
            nextChargeOn: const drift.Value('2026-12-05'),
            fee: drift.Value(43000 * quantity),
            unitFee: const drift.Value(43000),
            quantity: drift.Value(quantity),
            serverId: const drift.Value(80),
          ),
        );
    await Custody(db).post('cust-1', dispenser, quantity);
  }

  Future<List<PendingChange>> pendingOf(PendingEntity entity) async => [
    for (final c in await DriftPendingChangeRepository(db).getPending())
      if (c.entity == entity) c,
  ];

  Future<Map<String, dynamic>> bodyOf(
    EntityPusher pusher,
    PendingEntity entity,
  ) async => (await pusher.plan(await pendingOf(entity))).records.single.body;

  group('todayVisitIdFor', () {
    test('answers the stop of the customer visited today', () async {
      await todayVisitOfTheCustomer();

      expect(
        await DriftVisitRepository(db).todayVisitIdFor('cust-1', today: now),
        'stop-today',
      );
    });

    test('ignores another customer\'s visit of today and a visit of '
        'yesterday', () async {
      await todayVisitOfAnotherCustomer();
      await yesterdayVisitOfTheCustomer();

      expect(
        await DriftVisitRepository(db).todayVisitIdFor('cust-1', today: now),
        isNull,
      );
    });

    test('a stop of today not visited yet has no visit to link', () async {
      await stop('stop-today', customerId: 'cust-1', routeId: 'r-today');

      expect(
        await DriftVisitRepository(db).todayVisitIdFor('cust-1', today: now),
        isNull,
      );
    });
  });

  group('the profile "Alquiler" tab', () {
    /// Lets the in-memory database answer; its queries run outside fake
    /// time.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    Future<void> pumpProfile(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => now),
            rentalDeliveriesEnabledProvider.overrideWithValue(true),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const CustomerProfileScreen(customerId: 'cust-1'),
          ),
        ),
      );
      await settle(tester);
      await tester.ensureVisible(find.text('Alquiler'));
      await tester.tap(find.text('Alquiler'));
      await settle(tester);
    }

    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    }

    Future<void> tapText(WidgetTester tester, String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.tap(find.text(text));
      await settle(tester);
    }

    Future<void> tapKey(WidgetTester tester, Key key) async {
      await tester.ensureVisible(find.byKey(key));
      await tester.tap(find.byKey(key));
      await settle(tester);
    }

    /// "Dar de alta el alquiler" of 1 dispenser, left as debt; answers the
    /// start's queued change, the dispenser it carried and its push body.
    Future<(PendingChange, String?, Map<String, dynamic>)> start(
      WidgetTester tester,
    ) async {
      await pumpProfile(tester);
      await tapText(tester, 'Dar de alta el alquiler');
      expect(find.byType(StartRentalSheet), findsOneWidget);
      await tapKey(tester, StartRentalSheet.debtKey);
      await tapKey(tester, StartRentalSheet.confirmKey);

      final rental = await db.select(db.customerRentalTable).getSingle();
      final change = (await pendingOf(
        PendingEntity.customerRentalStart,
      )).single;
      final movement =
          await (db.select(db.containerMovementTable)..where(
                (t) =>
                    t.rentalStartId.equals(rental.rentalId) &
                    t.containerType.equals(dispenser),
              ))
              .getSingle();
      final body = await bodyOf(
        CustomerRentalStartPusher(db, today: () => now, rentalDeliveries: true),
        PendingEntity.customerRentalStart,
      );
      return (change, movement.visitId, body);
    }

    /// "Dar de baja el alquiler" with the dispenser back; answers the
    /// ending's queued change, the dispenser it carried and its push body.
    Future<(PendingChange, String?, Map<String, dynamic>)> end(
      WidgetTester tester,
    ) async {
      await activeRental();
      await pumpProfile(tester);
      await tapText(tester, 'Dar de baja el alquiler');
      await tester.tap(find.text('Se mudó'));
      await tester.pump();
      await tapKey(tester, EndRentalSheet.confirmKey);

      final change = (await pendingOf(
        PendingEntity.customerRentalEnding,
      )).single;
      final movement = await db.select(db.containerMovementTable).getSingle();
      expect(movement.rentalEndingId, 'rent-1');
      final body = await bodyOf(
        CustomerRentalEndingPusher(
          db,
          today: () => now,
          rentalDeliveries: true,
        ),
        PendingEntity.customerRentalEnding,
      );
      return (change, movement.visitId, body);
    }

    /// "Cambiar cantidad" from 1 to 2, delivering the new dispenser now;
    /// answers the change's visit, the dispenser it carried and its push
    /// body.
    Future<(String?, String?, Map<String, dynamic>)> changeQuantity(
      WidgetTester tester,
    ) async {
      await activeRental();
      await pumpProfile(tester);
      await tapText(tester, 'Cambiar cantidad');
      expect(find.byType(ChangeRentalQuantitySheet), findsOneWidget);
      await tapKey(tester, ChangeRentalQuantitySheet.confirmKey);

      final change = await db
          .select(db.customerRentalQuantityChangeTable)
          .getSingle();
      expect((change.quantity, change.dispensersMoved), (2, 1));
      final movement = await db.select(db.containerMovementTable).getSingle();
      expect(movement.rentalQuantityChangeId, change.changeId);
      final body = await bodyOf(
        CustomerRentalQuantityChangePusher(db, today: () => now),
        PendingEntity.customerRentalQuantityChange,
      );
      return (change.visitId, movement.visitId, body);
    }

    void expectNoVisit(Map<String, dynamic> body) {
      expect(body.containsKey('visit_id'), isFalse);
      expect(body.containsKey('visit_uuid'), isFalse);
    }

    group('with a visit of the customer today', () {
      testWidgets('"Corregir bidones a favor" opens the correction on the '
          'units of the product and records it, linked to the visit (S4)', (
        tester,
      ) async {
        try {
          await todayVisitOfTheCustomer();
          await activeRental();
          await db
              .into(db.customerProductCreditTable)
              .insert(
                CustomerProductCreditTableCompanion.insert(
                  customerId: 'cust-1',
                  productId: 'water',
                  balance: const drift.Value(4),
                ),
              );
          await pumpProfile(tester);
          await tapText(tester, 'Corregir bidones a favor');

          expect(find.byType(BalanceCorrectionSheet), findsOneWidget);
          expect(find.text('Bidones a favor · Bidón 20L'), findsOneWidget);
          // The units target is the selected one: its own count field.
          expect(find.text('A favor'), findsOneWidget);
          await tester.enterText(
            find.byKey(BalanceCorrectionSheet.countFieldKey),
            '6',
          );
          await tester.enterText(
            find.byKey(BalanceCorrectionSheet.reasonFieldKey),
            'Conteo en el domicilio',
          );
          await tester.pump();
          expect(find.text('Pasa de 4 a 6'), findsOneWidget);
          final confirm = find.widgetWithText(
            FilledButton,
            'Guardar corrección',
          );
          await tester.ensureVisible(confirm);
          await tester.tap(confirm);
          await settle(tester);

          final correction = await db
              .select(db.balanceCorrectionTable)
              .getSingle();
          expect(correction.target, 'units');
          expect(correction.productId, 'water');
          expect(correction.containerType, isNull);
          expect((correction.counted, correction.seenBalance), (6, 4));
          expect(correction.visitId, 'stop-today');
          expect(
            (await db.select(db.customerProductCreditTable).getSingle())
                .balance,
            6,
          );
          expect(find.byType(BalanceCorrectionSheet), findsNothing);
        } finally {
          await unmount(tester);
        }
      });

      testWidgets('the start, its dispenser and its body carry it', (
        tester,
      ) async {
        try {
          await todayVisitOfTheCustomer();
          final (change, movementVisit, body) = await start(tester);

          expect(change.payload!['visitId'], 'stop-today');
          expect(movementVisit, 'stop-today');
          expect(body['visit_id'], 77);
          expect(body['dispensers_delivered'], 1);
        } finally {
          await unmount(tester);
        }
      });

      testWidgets('the ending, its dispenser and its body carry it', (
        tester,
      ) async {
        try {
          await todayVisitOfTheCustomer();
          final (change, movementVisit, body) = await end(tester);

          expect(change.payload!['visitId'], 'stop-today');
          expect(movementVisit, 'stop-today');
          expect(body['visit_id'], 77);
          expect(body['dispensers_returned'], 1);
        } finally {
          await unmount(tester);
        }
      });

      testWidgets('the quantity change, its dispenser and its body carry '
          'it', (tester) async {
        try {
          await todayVisitOfTheCustomer();
          final (changeVisit, movementVisit, body) = await changeQuantity(
            tester,
          );

          expect(changeVisit, 'stop-today');
          expect(movementVisit, 'stop-today');
          expect(body['visit_id'], 77);
          expect(body['dispensers_moved'], 1);
        } finally {
          await unmount(tester);
        }
      });
    });

    for (final (label, setUpVisit) in [
      ('only another customer\'s visit today', todayVisitOfAnotherCustomer),
      ('only a visit of the customer yesterday', yesterdayVisitOfTheCustomer),
    ]) {
      group('with $label', () {
        testWidgets('the start goes without a visit', (tester) async {
          try {
            await setUpVisit();
            final (change, movementVisit, body) = await start(tester);

            expect(change.payload!['visitId'], isNull);
            expect(movementVisit, isNull);
            expectNoVisit(body);
          } finally {
            await unmount(tester);
          }
        });

        testWidgets('the ending goes without a visit', (tester) async {
          try {
            await setUpVisit();
            final (change, movementVisit, body) = await end(tester);

            expect(change.payload!['visitId'], isNull);
            expect(movementVisit, isNull);
            expectNoVisit(body);
          } finally {
            await unmount(tester);
          }
        });

        testWidgets('the quantity change goes without a visit', (tester) async {
          try {
            await setUpVisit();
            final (changeVisit, movementVisit, body) = await changeQuantity(
              tester,
            );

            expect(changeVisit, isNull);
            expect(movementVisit, isNull);
            expectNoVisit(body);
          } finally {
            await unmount(tester);
          }
        });
      });
    }
  });
}
