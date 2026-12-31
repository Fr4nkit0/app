import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/presentation/screens/customer_profile_screen.dart';
import 'package:app/features/rentals/presentation/widgets/end_rental_sheet.dart';
import 'package:app/features/rentals/presentation/widgets/start_rental_sheet.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/inventory/domain/models/truck_containers.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';

/// Lets the in-memory database answer; its queries run outside fake time.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// The subscription and units in favor on the customer card (S12, S13).
void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('cust-1'),
            name: 'Sanatorio',
            serverId: const drift.Value(10),
          ),
        );
    for (final (id, name, serverId, rental) in [
      ('water', 'Bidón 20L', 1, false),
      ('rental', 'Alquiler', 3, true),
    ]) {
      await db
          .into(db.productTable)
          .insert(
            ProductTableCompanion.insert(
              productId: drift.Value(id),
              name: name,
              price: 6500,
              isRental: drift.Value(rental),
              serverId: drift.Value(serverId),
            ),
          );
    }
    await db
        .into(db.customerRentalTable)
        .insert(
          CustomerRentalTableCompanion.insert(
            rentalId: const drift.Value('rent-1'),
            customerId: 'cust-1',
            productId: 'rental',
            startedOn: const drift.Value('2026-11-05'),
            nextChargeOn: const drift.Value('2026-12-05'),
            serverId: const drift.Value(80),
          ),
        );
    await db
        .into(db.customerProductCreditTable)
        .insert(
          CustomerProductCreditTableCompanion.insert(
            customerId: 'cust-1',
            productId: 'water',
            balance: const drift.Value(4),
          ),
        );
  });
  tearDown(() => db.close());

  Future<void> pumpProfile(
    WidgetTester tester, {
    bool openRentalTab = true,
  }) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          // Dispensers loaded on today's truck: a start or raise that
          // delivers one needs them (field test 5, S12, L8).
          truckContainersProvider.overrideWith(
            (ref, code) => Stream.value(
              const TruckContainers(
                loaded: 20,
                remaining: 20,
                hasActivity: true,
              ),
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const CustomerProfileScreen(customerId: 'cust-1'),
        ),
      ),
    );
    await settle(tester);
    if (openRentalTab) {
      await tester.ensureVisible(find.text('Alquiler'));
      await tester.tap(find.text('Alquiler'));
      await settle(tester);
    }
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  testWidgets('the card shows the subscription and the '
      'units in favor', (tester) async {
    await pumpProfile(tester);

    expect(find.text('Alquiler del dispenser'), findsOneWidget);
    expect(find.text('Activo · Próximo cobro 05/12'), findsOneWidget);
    expect(find.text('4 bidones a favor'), findsOneWidget);
    expect(find.text('Dar de baja el alquiler'), findsOneWidget);
    expect(find.textContaining('bono'), findsNothing);
    await unmount(tester);
  });

  testWidgets('the rental lives in its own "Alquiler" tab, not above the '
      'tabs', (tester) async {
    await pumpProfile(tester, openRentalTab: false);

    expect(find.text('Alquiler'), findsOneWidget);
    expect(find.text('Alquiler del dispenser'), findsNothing);
    expect(find.text('4 bidones a favor'), findsNothing);
    expect(find.text('Dar de baja el alquiler'), findsNothing);

    await tester.ensureVisible(find.text('Alquiler'));
    await tester.tap(find.text('Alquiler'));
    await settle(tester);

    expect(find.text('Alquiler del dispenser'), findsOneWidget);
    expect(find.text('4 bidones a favor'), findsOneWidget);
    expect(find.text('Dar de baja el alquiler'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('ending it asks for a reason and whether the dispenser came '
      'back, "Otro" needs the text, and the ending is queued', (tester) async {
    await pumpProfile(tester);

    await tester.ensureVisible(find.text('Dar de baja el alquiler'));
    await tester.tap(find.text('Dar de baja el alquiler'));
    await settle(tester);

    for (final reason in ['Dejó de pagar', 'Se mudó', 'Otro']) {
      expect(find.text(reason), findsOneWidget);
    }
    expect(find.text('Devolvió el dispenser'), findsNothing);
    expect(find.text('¿Devolvió el dispenser?'), findsOneWidget);
    final confirm = find.byKey(EndRentalSheet.confirmKey);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

    await tester.tap(find.text('Otro'));
    await tester.pump();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(
      find.byKey(EndRentalSheet.otherFieldKey),
      'Cerró el local',
    );
    await tester.pump();
    // The dispenser question starts on Sí (S12 c): the reason is enough.
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    // No asks first.
    await tester.tap(find.byKey(EndRentalSheet.returnedNoKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);

    await tester.tap(confirm);
    await settle(tester);

    final rental = await db.select(db.customerRentalTable).getSingle();
    expect(rental.enabled, isFalse);
    expect(rental.endReason, 'Cerró el local');
    final queued = await DriftPendingChangeRepository(db).getPending();
    expect(queued.single.entity, PendingEntity.customerRentalEnding);
    expect(await db.select(db.containerMovementTable).get(), isEmpty);
    expect(find.text('Alquiler del dispenser'), findsNothing);
    await unmount(tester);
  });

  testWidgets('answering "Sí" records the dispenser return with the ending', (
    tester,
  ) async {
    await db
        .into(db.containerTypeTable)
        .insert(
          ContainerTypeTableCompanion.insert(
            id: const drift.Value(5),
            code: 'FRIO_Y_CALOR',
          ),
        );
    await (db.update(db.productTable)
          ..where((t) => t.productId.equals('rental')))
        .write(const ProductTableCompanion(containerTypeId: drift.Value(5)));
    await pumpProfile(tester);

    await tester.ensureVisible(find.text('Dar de baja el alquiler'));
    await tester.tap(find.text('Dar de baja el alquiler'));
    await settle(tester);
    await tester.tap(find.text('Dejó de pagar'));
    await tester.tap(find.byKey(EndRentalSheet.returnedYesKey));
    await tester.pump();
    await tester.tap(find.byKey(EndRentalSheet.confirmKey));
    await settle(tester);

    final movement = await db.select(db.containerMovementTable).getSingle();
    expect(movement.containerType, 'FRIO_Y_CALOR');
    expect(movement.returnedQuantity, 1);
    expect(find.text('Alquiler dado de baja'), findsOneWidget);
    await unmount(tester);
  });

  group('start and charge day (S17)', () {
    Future<void> seedCatalog() async {
      for (final (id, code) in [(1, 'BIDON_20L'), (5, 'FRIO_Y_CALOR')]) {
        await db
            .into(db.containerTypeTable)
            .insert(
              ContainerTypeTableCompanion.insert(
                id: drift.Value(id),
                code: code,
              ),
            );
      }
      await (db.update(db.productTable)
            ..where((t) => t.productId.equals('rental')))
          .write(const ProductTableCompanion(containerTypeId: drift.Value(5)));
      await (db.update(
        db.productTable,
      )..where((t) => t.productId.equals('water'))).write(
        const ProductTableCompanion(
          containerTypeId: drift.Value(1),
          stock: drift.Value(10),
        ),
      );
      await db
          .into(db.productInclusionTable)
          .insert(
            ProductInclusionTableCompanion.insert(
              productId: 'rental',
              includedProductId: 'water',
              quantity: 4,
            ),
          );
      await db.delete(db.customerRentalTable).go();
    }

    testWidgets('a customer without an active rental can start one: product, '
        'dispenser and how many bidones to leave', (tester) async {
      await seedCatalog();
      await pumpProfile(tester);

      final action = find.text('Dar de alta el alquiler');
      expect(action, findsOneWidget);
      await tester.ensureVisible(action);
      await tester.tap(action);
      await settle(tester);

      expect(find.text('Alquiler'), findsWidgets);
      expect(find.text('Se entrega el Dispenser Frío y Calor'), findsOneWidget);
      expect(find.byKey(StartRentalSheet.bidonesCountKey), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(StartRentalSheet.bidonesCountKey)).data,
        '4',
      );
      await tester.tap(find.byKey(StartRentalSheet.fewerKey));
      await tester.pump();
      expect(
        tester.widget<Text>(find.byKey(StartRentalSheet.bidonesCountKey)).data,
        '3',
      );
      // Never above the included quantity.
      await tester.tap(find.byKey(StartRentalSheet.moreKey));
      await tester.tap(find.byKey(StartRentalSheet.moreKey));
      await tester.pump();
      expect(
        tester.widget<Text>(find.byKey(StartRentalSheet.bidonesCountKey)).data,
        '4',
      );
      await tester.tap(find.byKey(StartRentalSheet.fewerKey));
      await tester.pump();
      // The first fee is required: left as debt (S6 b).
      await tester.ensureVisible(find.byKey(StartRentalSheet.debtKey));
      await tester.tap(find.byKey(StartRentalSheet.debtKey));
      await tester.pump();

      await tester.ensureVisible(find.byKey(StartRentalSheet.confirmKey));
      await tester.tap(find.byKey(StartRentalSheet.confirmKey));
      await settle(tester);

      final rental = await db.select(db.customerRentalTable).getSingle();
      expect(rental.enabled, isTrue);
      expect(rental.startedOn, isNotNull);
      final movements = await db.select(db.containerMovementTable).get();
      expect(
        movements
            .where((m) => m.containerType == 'FRIO_Y_CALOR')
            .single
            .deliveredQuantity,
        1,
      );
      // 4 already in favor + 4 included - 3 left now.
      expect(
        (await db.select(db.customerProductCreditTable).getSingle()).balance,
        5,
      );
      expect(
        find.text(
          'Alquiler dado de alta. Dejaste 3 bidones; quedan 5 a favor.',
        ),
        findsOneWidget,
      );
      await unmount(tester);
    });

    testWidgets('the start sheet offers to take back the containers held '
        'before the start, not the ones the start leaves (S6 a)', (
      tester,
    ) async {
      await seedCatalog();
      await db
          .into(db.customerContainerBalanceTable)
          .insert(
            CustomerContainerBalanceTableCompanion.insert(
              customerId: 'cust-1',
              containerType: 'BIDON_20L',
              quantity: const drift.Value(2),
            ),
          );
      await pumpProfile(tester);

      final action = find.text('Dar de alta el alquiler');
      await tester.ensureVisible(action);
      await tester.tap(action);
      await settle(tester);

      expect(find.text('Envases que devuelve'), findsOneWidget);
      // The dispenser the start leaves is not held yet.
      expect(
        find.byKey(StartRentalSheet.returnCountKey('FRIO_Y_CALOR')),
        findsNothing,
      );
      final count = find.byKey(StartRentalSheet.returnCountKey('BIDON_20L'));
      expect(tester.widget<Text>(count).data, '0');
      final more = find.byKey(StartRentalSheet.returnMoreKey('BIDON_20L'));
      await tester.ensureVisible(more);
      for (var i = 0; i < 3; i++) {
        await tester.tap(more, warnIfMissed: false);
        await tester.pump();
      }
      // Capped at the 2 held before, not the 2 + 4 the start delivers.
      expect(tester.widget<Text>(count).data, '2');
      // The first fee is required: left as debt (S6 b).
      await tester.ensureVisible(find.byKey(StartRentalSheet.debtKey));
      await tester.tap(find.byKey(StartRentalSheet.debtKey));
      await tester.pump();

      await tester.ensureVisible(find.byKey(StartRentalSheet.confirmKey));
      await tester.tap(find.byKey(StartRentalSheet.confirmKey));
      await settle(tester);

      final bidones = (await db.select(db.containerMovementTable).get())
          .singleWhere((m) => m.containerType == 'BIDON_20L');
      expect((bidones.deliveredQuantity, bidones.returnedQuantity), (4, 2));
      final custody = await (db.select(
        db.customerContainerBalanceTable,
      )..where((t) => t.containerType.equals('BIDON_20L'))).getSingle();
      expect(custody.quantity, 4);
      // 4 already in favor + 4 included - 4 left now.
      expect(
        find.text(
          'Alquiler dado de alta. Dejaste 4 bidones; quedan 4 a favor.',
        ),
        findsOneWidget,
      );
      await unmount(tester);
    });

    testWidgets('an active rental shows no start action; an undated one '
        'offers to load the charge day', (tester) async {
      await (db.update(
        db.customerRentalTable,
      )..where((t) => t.rentalId.equals('rent-1'))).write(
        const CustomerRentalTableCompanion(
          startedOn: drift.Value(null),
          nextChargeOn: drift.Value(null),
          fee: drift.Value(43000),
        ),
      );
      // The fee is the customer's price for the rental product today
      // (field test 7, S3): the list price, without an agreement.
      await (db.update(db.productTable)
            ..where((t) => t.productId.equals('rental')))
          .write(const ProductTableCompanion(price: drift.Value(43000)));
      await pumpProfile(tester);

      expect(find.text('Dar de alta el alquiler'), findsNothing);
      expect(find.text('Sin día de cobro'), findsOneWidget);
      expect(find.text('Cuota \$43.000'), findsOneWidget);
      final load = find.text('Cargar día de cobro');
      expect(load, findsOneWidget);
      await tester.ensureVisible(load);
      await tester.tap(load);
      await settle(tester);
      await tester.tap(find.text('OK'));
      await settle(tester);

      final rental = await db.select(db.customerRentalTable).getSingle();
      expect(rental.chargeDay, isNotNull);
      expect(rental.nextChargeOn, isNotNull);
      final queued = await DriftPendingChangeRepository(db).getPending();
      expect(queued.single.entity, PendingEntity.customerRentalSchedule);
      await unmount(tester);
    });

    testWidgets('a dated rental shows its fee, charge day and last charges '
        'and no charge-day action', (tester) async {
      await (db.update(
        db.customerRentalTable,
      )..where((t) => t.rentalId.equals('rent-1'))).write(
        const CustomerRentalTableCompanion(
          fee: drift.Value(43000),
          chargeDay: drift.Value(5),
          lastCharges: drift.Value(
            '[{"period_start":"2026-11-05","amount":43000}]',
          ),
        ),
      );
      // The fee is the customer's price for the rental product today
      // (field test 7, S3): the list price, without an agreement.
      await (db.update(db.productTable)
            ..where((t) => t.productId.equals('rental')))
          .write(const ProductTableCompanion(price: drift.Value(43000)));
      await pumpProfile(tester);

      expect(find.text('Cuota \$43.000'), findsOneWidget);
      expect(find.text('Día de cobro 5'), findsOneWidget);
      expect(find.text('Últimos cobros'), findsOneWidget);
      expect(find.text('05/11/2026 · \$43.000'), findsOneWidget);
      expect(find.text('Cargar día de cobro'), findsNothing);
      await unmount(tester);
    });
  });
}
