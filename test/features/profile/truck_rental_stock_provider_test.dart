import 'package:drift/drift.dart' as drift;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/inventory/domain/models/truck_containers.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/usecases/register_debt_payment.usecase.dart';
import 'package:app/features/products/data/repositories/drift.product.repository.dart';
import 'package:app/features/profile/models/truck_rental_stock.dart';
import 'package:app/features/profile/providers/truck_rental_stock_provider.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/domain/usecases/start_rental.usecase.dart';
import 'package:app/features/sales/data/repositories/drift.sale.repository.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';
import 'package:app/features/sync/pull/truck_container_load_applier.dart';

import '../sync/pull/pull_support.dart';

/// "Carga en la camioneta" shows the rentals the driver can still start
/// (field test 5, S16): the dispensers the office loaded on today's truck as
/// a container load (route_container_loads, L8) for each rental product's
/// container type, minus what the route delivered plus what came back.
void main() {
  const dispenser = 'FRIO_Y_CALOR';
  final today = DateTime(2026, 12, 5, 9);
  late AppDatabase db;
  late ProviderContainer container;

  Future<void> seedCatalog({String? description = 'Dispenser Frío y Calor'}) =>
      db.batch((b) {
        b.insert(
          db.containerTypeTable,
          ContainerTypeTableCompanion.insert(
            id: const drift.Value(5),
            code: dispenser,
            description: drift.Value(description),
          ),
        );
        b.insert(
          db.productTable,
          ProductTableCompanion.insert(
            productId: const drift.Value('rental'),
            name: 'Alquiler Dispenser',
            price: 43000,
            isRental: const drift.Value(true),
            containerTypeId: const drift.Value(5),
            serverId: const drift.Value(3),
          ),
        );
      });

  Future<void> seedTodayRoute() async {
    await seedRoute(db, id: 'r-1', serverId: 100, date: '2026-12-05');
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
  }

  /// The office's load as the pull downloads it.
  Future<void> pullLoad(int quantity) async =>
      TruckContainerLoadApplier(db).applyChanges({
        'route_container_loads': [
          {
            'id': 1,
            'route_id': 100,
            'container_type_id': 5,
            'quantity': quantity,
            'type': 'load',
            'reason': null,
            'loaded_at': '2026-12-05T11:00:00Z',
          },
        ],
      }, await pullContext(db));

  Future<void> startRentalInVisit() =>
      StartRentalUseCase(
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
        transaction: driftTransactionRunner(db),
        now: () => today,
      ).execute(
        customer: Customer(
          id: 'c-1',
          name: 'Kiosco',
          addresses: const [],
          preferences: const [],
        ),
        productId: 'rental',
        dispensersDelivered: 1,
        bidones: 0,
        visitId: 'stop-1',
      );

  /// The provider's value once it settles on one matching [expected].
  Future<List<TruckRentalStock>> stock({
    List<TruckRentalStock>? expected,
  }) async {
    for (var i = 0; i < 50; i++) {
      final value = await container.read(truckRentalStockProvider.future);
      if (expected == null || _sameList(value, expected)) return value;
      await pumpEventQueue();
    }
    return container.read(truckRentalStockProvider.future);
  }

  setUp(() async {
    db = memoryDatabase();
    await seedCustomer(db, id: 'c-1', serverId: 10);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => today),
      ],
    );
    container.listen(truckRentalStockProvider, (_, _) {});
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('a dispenser load pulled for today\'s route shows as one rental '
      'available, named after the dispenser', () async {
    await seedCatalog();
    await seedTodayRoute();
    await pullLoad(1);

    const expected = [
      TruckRentalStock(
        containerType: dispenser,
        label: 'Dispenser Frío y Calor',
        truck: TruckContainers(loaded: 1, remaining: 1, hasActivity: true),
        productIds: {'rental'},
      ),
    ];
    expect(await stock(expected: expected), expected);
  });

  test('a rental started in a visit today takes the available rental '
      'off', () async {
    await seedCatalog();
    await seedTodayRoute();
    await pullLoad(1);
    await stock();

    await startRentalInVisit();

    const expected = [
      TruckRentalStock(
        containerType: dispenser,
        label: 'Dispenser Frío y Calor',
        truck: TruckContainers(loaded: 1, remaining: 0, hasActivity: true),
        productIds: {'rental'},
      ),
    ];
    expect(await stock(expected: expected), expected);
  });

  test('without a catalog description the rental product names it', () async {
    await seedCatalog(description: null);
    await seedTodayRoute();
    await pullLoad(2);

    const expected = [
      TruckRentalStock(
        containerType: dispenser,
        label: 'Alquiler Dispenser',
        truck: TruckContainers(loaded: 2, remaining: 2, hasActivity: true),
        productIds: {'rental'},
      ),
    ];
    expect(await stock(expected: expected), expected);
  });

  test('a route today without dispenser loads is reported without '
      'activity', () async {
    await seedCatalog();
    await seedTodayRoute();

    expect(await stock(), const [
      TruckRentalStock(
        containerType: dispenser,
        label: 'Dispenser Frío y Calor',
        truck: TruckContainers(loaded: 0, remaining: 0, hasActivity: false),
        productIds: {'rental'},
      ),
    ]);
  });

  test('nothing without a route today', () async {
    await seedCatalog();
    await seedRoute(db, id: 'r-old', serverId: 99, date: '2026-12-04');

    expect(await stock(), isEmpty);
  });

  test('nothing without rental products', () async {
    await seedTodayRoute();

    expect(await stock(), isEmpty);
  });
}

bool _sameList(List<TruckRentalStock> a, List<TruckRentalStock> b) =>
    a.length == b.length &&
    [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((same) => same);
