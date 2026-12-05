import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/inventory/domain/models/truck_skeletons.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/usecases/register_debt_payment.usecase.dart';
import 'package:app/features/products/data/repositories/drift.product.repository.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/domain/models/rental_end_reason.dart';
import 'package:app/features/rentals/domain/usecases/change_rental_quantity.usecase.dart';
import 'package:app/features/rentals/domain/usecases/end_rental.usecase.dart';
import 'package:app/features/rentals/domain/usecases/start_rental.usecase.dart';
import 'package:app/features/sales/data/repositories/drift.sale.repository.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/push/container_movement_pusher.dart';

/// Field test 5, S17: a rental start, raise or ending the driver registers
/// in the app moves today's truck dispensers, also from the customer
/// profile without a visit today; with no route today nothing changes.
void main() {
  late AppDatabase db;
  final today = DateTime(2026, 12, 5, 10);
  final customer = Customer(
    id: 'c-1',
    name: 'Kiosco',
    addresses: const [],
    preferences: const [],
  );

  Future<void> seed({required bool route, int load = 1}) async {
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-1'),
            name: 'Kiosco',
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
    if (!route) return;
    await db
        .into(db.routeTable)
        .insert(
          RouteTableCompanion.insert(
            routeId: const drift.Value('r-1'),
            route_date: '2026-12-05',
          ),
        );
    await db
        .into(db.routeStopTable)
        .insert(
          RouteStopTableCompanion.insert(
            routeStopId: const drift.Value('stop-1'),
            routeId: 'r-1',
            customerId: 'c-1',
            sequence: 1,
            scheduledAt: DateTime(2026, 12, 5),
          ),
        );
    await db
        .into(db.routeContainerLoadTable)
        .insert(
          RouteContainerLoadTableCompanion.insert(
            id: const drift.Value(1),
            routeId: 'r-1',
            containerType: 'FRIO_Y_CALOR',
            quantity: load,
            type: 'load',
            loadedAt: DateTime(2026, 12, 5, 8),
          ),
        );
  }

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<TruckContainers?> dispensers() => DriftInventoryRepository(
    db,
  ).watchTruckContainers(today, 'FRIO_Y_CALOR').first;

  StartRentalUseCase start({bool carryDispenser = false}) => StartRentalUseCase(
    DriftRentalRepository(db),
    inventory: DriftInventoryRepository(db),
    products: DriftProductRepository(db),
    registerSale: RegisterSaleUseCase(
      saleRepo: DriftSaleRepository(db),
      paymentRepo: DriftPaymentRepository(db),
      inventoryRepo: DriftInventoryRepository(db),
      transaction: driftTransactionRunner(db),
    ),
    registerPayment: RegisterDebtPaymentUseCase(
      paymentRepo: DriftPaymentRepository(db),
      transaction: driftTransactionRunner(db),
    ),
    carryDispenser: carryDispenser,
    transaction: driftTransactionRunner(db),
    now: () => today,
  );

  EndRentalUseCase end({bool carryDispenser = false}) => EndRentalUseCase(
    DriftRentalRepository(db),
    inventory: DriftInventoryRepository(db),
    carryDispenser: carryDispenser,
    transaction: driftTransactionRunner(db),
    now: () => today,
  );

  ChangeRentalQuantityUseCase change() => ChangeRentalQuantityUseCase(
    DriftRentalRepository(db),
    inventory: DriftInventoryRepository(db),
    enabled: true,
    transaction: driftTransactionRunner(db),
    now: () => today,
  );

  Future<String> rentalId() async =>
      (await db.select(db.customerRentalTable).getSingle()).rentalId;

  Future<List<ContainerMovementTableData>> dispenserMovements() => (db.select(
    db.containerMovementTable,
  )..where((t) => t.containerType.equals('FRIO_Y_CALOR'))).get();

  group('with a route today', () {
    for (final carry in [false, true]) {
      test('a start from the profile without a visit takes the dispenser '
          'off the truck (carried: $carry)', () async {
        await seed(route: true);
        expect((await dispensers())!.remaining, 1);

        await start(carryDispenser: carry).execute(
          customer: customer,
          productId: 'rental',
          dispensersDelivered: 1,
          bidones: 0,
        );

        expect((await dispensers())!.remaining, 0);
        final movement = (await dispenserMovements()).single;
        expect(movement.visitId, isNull);
        expect(movement.routeId, 'r-1');
      });

      test('an ending from the profile returning the dispenser puts it back '
          'on the truck (carried: $carry)', () async {
        await seed(route: true);
        await start(carryDispenser: carry).execute(
          customer: customer,
          productId: 'rental',
          dispensersDelivered: 1,
          bidones: 0,
        );
        expect((await dispensers())!.remaining, 0);

        await end(carryDispenser: carry).execute(
          rentalId: await rentalId(),
          reason: RentalEndReason.moved,
          dispensersReturned: 1,
        );

        expect((await dispensers())!.remaining, 1);
      });
    }

    test('a raise from the profile takes the dispensers it delivers off the '
        'truck, and a lowering puts back the ones it takes', () async {
      await seed(route: true, load: 3);
      await start(carryDispenser: true).execute(
        customer: customer,
        productId: 'rental',
        dispensersDelivered: 1,
        bidones: 0,
      );
      expect((await dispensers())!.remaining, 2);

      await change().execute(
        rentalId: await rentalId(),
        quantity: 3,
        dispensersMoved: 2,
      );
      expect((await dispensers())!.remaining, 0);

      await change().execute(
        rentalId: await rentalId(),
        quantity: 2,
        dispensersMoved: 1,
      );
      expect((await dispensers())!.remaining, 1);
    });

    test('a start in a visit still counts once', () async {
      await seed(route: true);

      await start().execute(
        customer: customer,
        productId: 'rental',
        dispensersDelivered: 1,
        bidones: 0,
        visitId: 'stop-1',
      );

      expect((await dispensers())!.remaining, 0);
      final movement = (await dispenserMovements()).single;
      expect(movement.visitId, 'stop-1');
      expect(movement.routeId, 'r-1');
    });

    test('the dispenser movement pushed on its own carries no route: the '
        'wire body is unchanged', () async {
      await seed(route: true);
      await start().execute(
        customer: customer,
        productId: 'rental',
        dispensersDelivered: 1,
        bidones: 0,
      );

      final changes = await DriftPendingChangeRepository(db).getPending();
      final plan =
          await ContainerMovementPusher(
            db,
            today: () => today,
            rentalDeliveries: false,
          ).plan(
            changes
                .where((c) => c.entity == PendingEntity.containerMovement)
                .toList(),
          );

      final movement = (await dispenserMovements()).single;
      expect(plan.records.single.body, {
        'uuid': movement.containerMovementId,
        'customer_id': 10,
        'container_type_id': 5,
        'movement_type': 'DELIVERED',
        'quantity': 1,
      });
    });
  });

  test('with no route today nothing is counted and no route is set', () async {
    await seed(route: false);

    await start().execute(
      customer: customer,
      productId: 'rental',
      dispensersDelivered: 1,
      bidones: 0,
    );

    expect(await dispensers(), isNull);
    expect((await dispenserMovements()).single.routeId, isNull);
  });
}
