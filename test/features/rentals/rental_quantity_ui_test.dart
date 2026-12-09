import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/customers/presentation/screens/customer_profile_screen.dart';
import 'package:app/features/inventory/data/repositories/custody.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/domain/models/truck_containers.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/rentals/domain/models/rental_end_reason.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/presentation/widgets/change_rental_quantity_sheet.dart';
import 'package:app/features/rentals/presentation/widgets/end_rental_sheet.dart';
import 'package:app/features/rentals/presentation/widgets/start_rental_sheet.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';

/// What the driver sees of a rental of N dispensers (S14, S15): the start
/// asks how many, the ending how many come back, and "Cambiar cantidad"
/// changes it from the profile, only with RENTAL_DELIVERIES on.
void main() {
  const offer = RentalOffer(
    productId: 'rental',
    productName: 'Alquiler',
    containerType: 'FRIO_Y_CALOR',
    includedProductId: 'water',
    includedProductName: 'Bidón 20L',
    includedContainerType: 'BIDON_20L',
    includedQuantity: 4,
  );
  const types = [
    ContainerType(id: 1, code: 'BIDON_20L', label: 'Bidón 20L'),
    ContainerType(id: 5, code: 'FRIO_Y_CALOR', label: 'Dispenser'),
  ];

  void tallView(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  /// Opens [sheet] from a button; the returned getter reads its answer.
  Future<T? Function()> openSheet<T>(
    WidgetTester tester,
    Future<T?> Function(BuildContext context) sheet,
  ) async {
    tallView(tester);
    T? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: [MarilinTokens.light]),
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () async => result = await sheet(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return () => result;
  }

  Future<void> tapTimes(WidgetTester tester, Key key, int times) async {
    for (var i = 0; i < times; i++) {
      await tester.ensureVisible(find.byKey(key));
      await tester.tap(find.byKey(key), warnIfMissed: false);
      await tester.pump();
    }
  }

  String textOf(WidgetTester tester, Key key) =>
      tester.widget<Text>(find.byKey(key)).data!;

  group('the start sheet', () {
    Future<StartRentalChoice? Function()> open(
      WidgetTester tester, {
      Map<String, int> custody = const {},
      bool quantityEnabled = true,
      // Dispensers loaded on today's truck (S12, L8).
      Map<String, TruckContainers> truck = const {
        'FRIO_Y_CALOR': TruckContainers(
          loaded: 20,
          remaining: 20,
          hasActivity: true,
        ),
      },
    }) => openSheet(
      tester,
      (context) => showStartRentalSheet(
        context,
        offers: const [offer],
        containerTypes: types,
        custody: custody,
        fees: const {'rental': 43000},
        truck: truck,
        quantityEnabled: quantityEnabled,
      ),
    );

    Future<void> confirm(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(StartRentalSheet.confirmKey));
      await tester.tap(find.byKey(StartRentalSheet.confirmKey));
      await tester.pumpAndSettle();
    }

    testWidgets('with RENTAL_DELIVERIES off it asks no quantity and starts '
        '1', (tester) async {
      final result = await open(tester, quantityEnabled: false);

      expect(find.text('Cantidad de dispensers'), findsNothing);
      expect(find.text(r'Primera cuota: $43.000'), findsOneWidget);
      await tester.tap(find.byKey(StartRentalSheet.debtKey));
      await tester.pump();
      await confirm(tester);
      expect(result()!.quantity, 1);
      expect(result()!.dispensersDelivered, 1);
    });

    testWidgets('3 dispensers: the fee, the bidones and the dispensers × 3', (
      tester,
    ) async {
      final result = await open(tester);

      expect(find.text('Cantidad de dispensers'), findsOneWidget);
      expect(textOf(tester, StartRentalSheet.quantityCountKey), '1');
      await tapTimes(tester, StartRentalSheet.quantityMoreKey, 2);

      expect(textOf(tester, StartRentalSheet.quantityCountKey), '3');
      expect(find.text(r'Primera cuota: $129.000'), findsOneWidget);
      expect(find.text('Se entregan 3 dispensers'), findsOneWidget);
      expect(textOf(tester, StartRentalSheet.bidonesCountKey), '12');
      expect(find.text('Incluye 12 por mes.'), findsOneWidget);
      await tester.tap(find.byKey(StartRentalSheet.payNowKey));
      await tester.pump();
      await tester.tap(
        find.byKey(StartRentalSheet.methodKey(PaymentMethod.cash)),
      );
      await tester.pump();
      await confirm(tester);

      final choice = result()!;
      expect(choice.quantity, 3);
      expect(choice.dispensersDelivered, 3);
      expect(choice.bidones, 12);
      expect(choice.feePayment, const PaymentSplit(cash: 129000));
    });

    testWidgets('holding 1 of 3 it delivers 2 and the truck checks 2', (
      tester,
    ) async {
      final result = await open(
        tester,
        custody: const {'FRIO_Y_CALOR': 1},
        truck: const {
          'FRIO_Y_CALOR': TruckContainers(
            loaded: 2,
            remaining: 2,
            hasActivity: true,
          ),
        },
      );
      Color? truckColor() =>
          tester.widget<Text>(find.text('En el camión: 2')).style?.color;

      // One already held: nothing goes, no truck count.
      expect(find.text('Ya tiene el dispenser en comodato'), findsOneWidget);
      expect(find.text('En el camión: 2'), findsNothing);

      await tapTimes(tester, StartRentalSheet.quantityMoreKey, 2);
      expect(
        find.text('Se entregan 2 dispensers (ya tiene 1)'),
        findsOneWidget,
      );
      expect(truckColor(), MarilinTokens.light.textMuted);

      await tapTimes(tester, StartRentalSheet.quantityMoreKey, 1);
      expect(
        find.text('Se entregan 3 dispensers (ya tiene 1)'),
        findsOneWidget,
      );
      expect(truckColor(), MarilinTokens.light.destructive);

      await tapTimes(tester, StartRentalSheet.quantityFewerKey, 1);
      await tester.tap(find.byKey(StartRentalSheet.debtKey));
      await tester.pump();
      await confirm(tester);
      expect(result()!.quantity, 3);
      expect(result()!.dispensersDelivered, 2);
    });

    testWidgets('holding all 3 it delivers none', (tester) async {
      final result = await open(tester, custody: const {'FRIO_Y_CALOR': 3});

      await tapTimes(tester, StartRentalSheet.quantityMoreKey, 2);
      expect(
        find.text('Ya tiene los 3 dispensers en comodato'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(StartRentalSheet.debtKey));
      await tester.pump();
      await confirm(tester);
      expect(result()!.dispensersDelivered, 0);
    });

    testWidgets('goes from 1 to 20', (tester) async {
      await open(tester);
      final fewer = find.byKey(StartRentalSheet.quantityFewerKey);
      final more = find.byKey(StartRentalSheet.quantityMoreKey);

      expect(tester.widget<IconButton>(fewer).onPressed, isNull);
      await tapTimes(tester, StartRentalSheet.quantityMoreKey, 25);
      expect(textOf(tester, StartRentalSheet.quantityCountKey), '20');
      expect(tester.widget<IconButton>(more).onPressed, isNull);
    });

    testWidgets('fewer bidones chosen stay below the new maximum', (
      tester,
    ) async {
      await open(tester);
      await tapTimes(tester, StartRentalSheet.quantityMoreKey, 2);
      await tapTimes(tester, StartRentalSheet.fewerKey, 2);
      expect(textOf(tester, StartRentalSheet.bidonesCountKey), '10');

      await tapTimes(tester, StartRentalSheet.quantityFewerKey, 2);
      expect(textOf(tester, StartRentalSheet.bidonesCountKey), '4');
    });
  });

  group('the end sheet', () {
    Future<EndRentalChoice? Function()> open(
      WidgetTester tester, {
      int quantity = 3,
    }) => openSheet(
      tester,
      (context) => showEndRentalSheet(
        context,
        productName: 'Alquiler',
        quantity: quantity,
      ),
    );

    testWidgets('of 1 keeps Sí/No', (tester) async {
      await open(tester, quantity: 1);

      expect(find.text('¿Devolvió el dispenser?'), findsOneWidget);
      expect(find.byKey(EndRentalSheet.returnedCountKey), findsNothing);
    });

    testWidgets('of 3 asks how many come back, all by default', (tester) async {
      final result = await open(tester);

      expect(find.text('¿Cuántos dispensers devuelve?'), findsOneWidget);
      expect(find.byKey(EndRentalSheet.returnedYesKey), findsNothing);
      expect(textOf(tester, EndRentalSheet.returnedCountKey), '3');
      expect(
        tester
            .widget<IconButton>(find.byKey(EndRentalSheet.returnedMoreKey))
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Se mudó'));
      await tester.pump();
      await tester.tap(find.byKey(EndRentalSheet.confirmKey));
      await tester.pumpAndSettle();

      expect(result()!.dispensersReturned, 3);
      expect(result()!.reason, RentalEndReason.moved);
    });

    testWidgets('fewer than 3 asks first; backing out keeps the sheet', (
      tester,
    ) async {
      final result = await open(tester);

      await tester.tap(find.text('Se mudó'));
      await tapTimes(tester, EndRentalSheet.returnedFewerKey, 2);
      expect(textOf(tester, EndRentalSheet.returnedCountKey), '1');
      await tester.tap(find.byKey(EndRentalSheet.confirmKey));
      await tester.pumpAndSettle();
      expect(
        find.text('Quedan 2 dispensers en comodato sin alquiler. ¿Confirmás?'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.byKey(EndRentalSheet.confirmKey), findsOneWidget);
      expect(result(), isNull);

      await tester.tap(find.byKey(EndRentalSheet.confirmKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      expect(result()!.dispensersReturned, 1);
    });
  });

  group('the quantity change sheet', () {
    Future<ChangeRentalQuantityChoice? Function()> open(
      WidgetTester tester, {
      int current = 3,
      int? feePerDispenser = 43000,
      int held = 3,
    }) => openSheet(
      tester,
      (context) => showChangeRentalQuantitySheet(
        context,
        currentQuantity: current,
        feePerDispenser: feePerDispenser,
        held: held,
        // Dispensers loaded on today's truck (S12, L8).
        truck: const TruckContainers(
          loaded: 20,
          remaining: 20,
          hasActivity: true,
        ),
      ),
    );

    Future<void> confirm(WidgetTester tester) async {
      await tester.ensureVisible(
        find.byKey(ChangeRentalQuantitySheet.confirmKey),
      );
      await tester.tap(find.byKey(ChangeRentalQuantitySheet.confirmKey));
      await tester.pumpAndSettle();
    }

    testWidgets('up: the new fee from the next charge and the dispensers '
        'delivered now', (tester) async {
      final result = await open(tester);

      expect(textOf(tester, ChangeRentalQuantitySheet.quantityCountKey), '4');
      expect(
        find.text(r'Cuota nueva: $172.000 desde el próximo cobro'),
        findsOneWidget,
      );
      expect(find.text('No se cobra nada ahora.'), findsOneWidget);
      await tapTimes(tester, ChangeRentalQuantitySheet.quantityMoreKey, 1);
      expect(find.text('Dispensers que se entregan ahora'), findsOneWidget);
      expect(textOf(tester, ChangeRentalQuantitySheet.movedCountKey), '2');
      await tapTimes(tester, ChangeRentalQuantitySheet.movedFewerKey, 1);
      await confirm(tester);

      expect(result(), (quantity: 5, dispensersMoved: 1));
    });

    testWidgets('down: the dispensers taken back now, capped at the custody', (
      tester,
    ) async {
      final result = await open(tester, held: 1);

      await tapTimes(tester, ChangeRentalQuantitySheet.quantityFewerKey, 3);
      expect(textOf(tester, ChangeRentalQuantitySheet.quantityCountKey), '1');
      expect(find.text('Dispensers que devuelve ahora'), findsOneWidget);
      expect(
        find.text(r'Cuota nueva: $43.000 desde el próximo cobro'),
        findsOneWidget,
      );
      expect(textOf(tester, ChangeRentalQuantitySheet.movedCountKey), '1');
      expect(
        tester
            .widget<IconButton>(
              find.byKey(ChangeRentalQuantitySheet.movedMoreKey),
            )
            .onPressed,
        isNull,
      );
      await confirm(tester);

      expect(result(), (quantity: 1, dispensersMoved: 1));
    });

    testWidgets('the same quantity cannot be confirmed', (tester) async {
      await open(tester);

      await tapTimes(tester, ChangeRentalQuantitySheet.quantityFewerKey, 1);
      expect(textOf(tester, ChangeRentalQuantitySheet.quantityCountKey), '3');
      expect(find.byKey(ChangeRentalQuantitySheet.movedCountKey), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(ChangeRentalQuantitySheet.confirmKey),
            )
            .onPressed,
        isNull,
      );
    });
  });

  group('the profile "Alquiler" tab', () {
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
      await db
          .into(db.containerTypeTable)
          .insert(
            ContainerTypeTableCompanion.insert(
              id: const drift.Value(5),
              code: 'FRIO_Y_CALOR',
            ),
          );
      await db
          .into(db.productTable)
          .insert(
            ProductTableCompanion.insert(
              productId: const drift.Value('rental'),
              name: 'Alquiler',
              price: 43000,
              isRental: const drift.Value(true),
              containerTypeId: const drift.Value(5),
              serverId: const drift.Value(3),
            ),
          );
      await db
          .into(db.customerRentalTable)
          .insert(
            CustomerRentalTableCompanion.insert(
              rentalId: const drift.Value('rent-1'),
              customerId: 'cust-1',
              productId: 'rental',
              startedOn: const drift.Value('2026-11-05'),
              nextChargeOn: const drift.Value('2026-12-05'),
              fee: const drift.Value(129000),
              unitFee: const drift.Value(43000),
              quantity: const drift.Value(3),
              serverId: const drift.Value(80),
            ),
          );
      await Custody(db).post('cust-1', 'FRIO_Y_CALOR', 3);
    });
    tearDown(() => db.close());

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

    Future<void> pumpProfile(
      WidgetTester tester, {
      required bool rentalDeliveries,
    }) async {
      tallView(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            rentalDeliveriesEnabledProvider.overrideWithValue(rentalDeliveries),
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
      await tester.ensureVisible(find.text('Alquiler'));
      await tester.tap(find.text('Alquiler'));
      await settle(tester);
    }

    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    }

    testWidgets('with RENTAL_DELIVERIES off "Cambiar cantidad" is hidden', (
      tester,
    ) async {
      try {
        await pumpProfile(tester, rentalDeliveries: false);

        expect(find.text(r'3 dispensers · Cuota $129.000'), findsOneWidget);
        expect(find.text('Cambiar cantidad'), findsNothing);
      } finally {
        await unmount(tester);
      }
    });

    testWidgets('"Cambiar cantidad" changes it now and queues the change', (
      tester,
    ) async {
      try {
        await pumpProfile(tester, rentalDeliveries: true);

        await tester.ensureVisible(find.text('Cambiar cantidad'));
        await tester.tap(find.text('Cambiar cantidad'));
        await settle(tester);
        expect(find.byType(ChangeRentalQuantitySheet), findsOneWidget);
        await tester.tap(find.byKey(ChangeRentalQuantitySheet.confirmKey));
        await settle(tester);

        final rental = await db.select(db.customerRentalTable).getSingle();
        expect(rental.quantity, 4);
        final queued = await DriftPendingChangeRepository(db).getPending();
        expect(
          queued.single.entity,
          PendingEntity.customerRentalQuantityChange,
        );
        expect(await Custody(db).quantityOf('cust-1', 'FRIO_Y_CALOR'), 4);
        expect(find.text(r'4 dispensers · Cuota $172.000'), findsOneWidget);
      } finally {
        await unmount(tester);
      }
    });

    testWidgets('ending a rental of 3 asks how many come back', (tester) async {
      try {
        await pumpProfile(tester, rentalDeliveries: true);

        await tester.ensureVisible(find.text('Dar de baja el alquiler'));
        await tester.tap(find.text('Dar de baja el alquiler'));
        await settle(tester);
        await tester.tap(find.text('Se mudó'));
        await tester.pump();
        await tester.tap(find.byKey(EndRentalSheet.confirmKey));
        await settle(tester);

        final rental = await db.select(db.customerRentalTable).getSingle();
        expect(rental.enabled, isFalse);
        final movement = await db.select(db.containerMovementTable).getSingle();
        expect(movement.returnedQuantity, 3);
        expect(movement.rentalEndingId, 'rent-1');
        expect(await Custody(db).quantityOf('cust-1', 'FRIO_Y_CALOR'), 0);
      } finally {
        await unmount(tester);
      }
    });
  });
}
