import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/data/repositories/custody.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/rentals/data/repositories/drift_rental_delivery.repository.dart';
import 'package:app/features/rentals/data/repositories/product_credits.dart';
import 'package:app/features/rentals/domain/models/rental_delivery.dart';
import 'package:app/features/rentals/domain/usecases/cancel_rental_delivery.usecase.dart';
import 'package:app/features/rentals/domain/usecases/register_rental_delivery.usecase.dart';
import 'package:app/features/sales/domain/models/sale_draft_state.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';

import '../../support/fake_http_adapter.dart';

/// A delivery fully paid with units in favor: no sale, no payment (S1, S5).
void main() {
  late AppDatabase db;
  final deliveredAt = DateTime(2026, 11, 29, 10);
  final now = DateTime(2026, 11, 29, 11);
  const bidon = 'BIDON_20L';
  const skeleton = ContainerType.skeletonCode;
  final customer = Customer(
    id: 'c-1',
    name: 'Kiosco',
    addresses: const [],
    preferences: const [],
  );
  const water = Product(
    id: 'water',
    name: 'Bidón 20L',
    unitLabel: '',
    price: 6500,
    containerType: bidon,
  );

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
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
        .into(db.productTable)
        .insert(
          ProductTableCompanion.insert(
            productId: const drift.Value('water'),
            name: 'Bidón 20L',
            price: 6500,
            stock: const drift.Value(10),
            serverId: const drift.Value(1),
          ),
        );
    await ProductCredits(db).post('c-1', 'water', 4);
  });
  tearDown(() => db.close());

  RegisterRentalDeliveryUseCase registerUseCase() =>
      RegisterRentalDeliveryUseCase(
        repository: DriftRentalDeliveryRepository(db),
        inventory: DriftInventoryRepository(db),
        transaction: driftTransactionRunner(db),
      );

  CancelRentalDeliveryUseCase cancelUseCase({DateTime? at}) =>
      CancelRentalDeliveryUseCase(
        repository: DriftRentalDeliveryRepository(db),
        inventory: DriftInventoryRepository(db),
        transaction: driftTransactionRunner(db),
        now: () => at ?? now,
      );

  /// 3 bidones from the units in favor, 2 empty ones back, and one skeleton
  /// lent and one taken back.
  SaleDraftState draft({int quantity = 3}) => SaleDraftState(
    customer: customer,
    items: [SaleItem(product: water, quantity: quantity)],
    unitsInFavor: const {'water': 4},
    returnedContainers: const {bidon: 2},
    skeletonDelivered: 1,
    skeletonReturned: 1,
  );

  Future<RentalDelivery> deliver({
    String id = 'del-1',
    int quantity = 3,
    DateTime? date,
  }) async {
    final delivery = RentalDelivery(
      id: id,
      customerId: 'c-1',
      date: date ?? deliveredAt,
      lines: [RentalDeliveryLine(productId: 'water', quantity: quantity)],
    );
    await registerUseCase().execute(
      delivery,
      containerMovements: draft(
        quantity: quantity,
      ).toContainerMovements('c-1', null),
    );
    return delivery;
  }

  Future<int> units() async =>
      (await db.select(db.customerProductCreditTable).getSingle()).balance;
  Future<int> stock() async =>
      (await db.select(db.productTable).getSingle()).stock;
  Future<Map<String, int>> custody() async => {
    for (final b in await db.select(db.customerContainerBalanceTable).get())
      b.containerType: b.quantity,
  };
  Future<List<PendingChange>> pending() =>
      DriftPendingChangeRepository(db).getPending();

  group('registering a rental delivery', () {
    test('stores the delivery and its lines with no sale, payment or '
        'account entry', () async {
      await deliver();

      final row = await db.select(db.rentalDeliveryTable).getSingle();
      expect(row.rentalDeliveryId, 'del-1');
      expect(row.customerId, 'c-1');
      expect(row.deliveryDate, deliveredAt);
      expect(row.cancelledAt, isNull);
      expect(row.serverId, isNull);
      final line = await db.select(db.rentalDeliveryLineTable).getSingle();
      expect(line.rentalDeliveryId, 'del-1');
      expect(line.productId, 'water');
      expect(line.quantity, 3);

      expect(await db.select(db.saleTable).get(), isEmpty);
      expect(await db.select(db.saleItemTable).get(), isEmpty);
      expect(await db.select(db.paymentTable).get(), isEmpty);
      expect(await db.select(db.customerAccountEntryTable).get(), isEmpty);
    });

    test('takes the units in favor and the truck stock', () async {
      await deliver();

      expect(await units(), 1);
      expect(await stock(), 7);
    });

    test('records the containers, returns and skeletons linked to the '
        'delivery', () async {
      await deliver();

      final movements = await db.select(db.containerMovementTable).get();
      expect(movements, hasLength(2));
      for (final m in movements) {
        expect(m.rentalDeliveryId, 'del-1');
        expect(m.saleId, isNull);
      }
      final bidones = movements.singleWhere((m) => m.containerType == bidon);
      expect(bidones.deliveredQuantity, 3);
      expect(bidones.returnedQuantity, 2);
      final crate = movements.singleWhere((m) => m.containerType == skeleton);
      expect(crate.deliveredQuantity, 1);
      expect(crate.returnedQuantity, 1);
      expect(await custody(), {bidon: 1, skeleton: 0});
    });

    test('queues the delivery with its lines', () async {
      await deliver();

      final queued = await pending();
      final change = queued.singleWhere(
        (c) => c.entity == PendingEntity.rentalDelivery,
      );
      expect(change.entityId, 'del-1');
      expect(change.action, PendingAction.insert);
      expect(change.payload, {
        'rentalDeliveryId': 'del-1',
        'customerId': 'c-1',
        'visitId': null,
        'date': deliveredAt.toIso8601String(),
        'notes': null,
        'items': [
          {'productId': 'water', 'quantity': 3},
        ],
      });
      expect(PendingEntity.rentalDelivery.wireName, 'rental_delivery');
      expect([
        for (final c in queued) c.entity,
      ], isNot(contains(PendingEntity.sale)));
      final movement = queued.firstWhere(
        (c) => c.entity == PendingEntity.containerMovement,
      );
      expect(movement.payload?['rentalDeliveryId'], 'del-1');
      expect(movement.payload?['saleId'], isNull);
    });

    test('more units than the customer holds are accepted: the units go '
        'below zero', () async {
      await deliver(quantity: 6);

      expect(await units(), -2);
      expect(await stock(), 4);
      expect(await db.select(db.rentalDeliveryTable).get(), hasLength(1));
    });

    test('a delivery without lines, with a quantity below 1 or a repeated '
        'product is refused and writes nothing', () async {
      Future<void> refused(List<RentalDeliveryLine> lines) => expectLater(
        registerUseCase().execute(
          RentalDelivery(
            id: 'bad',
            customerId: 'c-1',
            date: deliveredAt,
            lines: lines,
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );

      await refused(const []);
      await refused(const [
        RentalDeliveryLine(productId: 'water', quantity: 0),
      ]);
      await refused(const [
        RentalDeliveryLine(productId: 'water', quantity: 1),
        RentalDeliveryLine(productId: 'water', quantity: 2),
      ]);

      expect(await db.select(db.rentalDeliveryTable).get(), isEmpty);
      expect(await units(), 4);
      expect(await stock(), 10);
      expect(await pending(), isEmpty);
    });
  });

  group('cancelling a rental delivery', () {
    test('gives back the units, the stock and the containers, and queues '
        'the cancellation', () async {
      await deliver();

      await cancelUseCase().execute('del-1', reason: '  mal cargada ');

      final row = await db.select(db.rentalDeliveryTable).getSingle();
      expect(row.cancelledAt, now);
      expect(row.cancellationReason, 'mal cargada');
      expect(await units(), 4);
      expect(await stock(), 10);
      expect(await custody(), {bidon: 0, skeleton: 0});

      final reversals = await (db.select(
        db.containerMovementTable,
      )..where((t) => t.reversesMovementId.isNotNull())).get();
      expect(reversals, hasLength(2));
      for (final r in reversals) {
        expect(r.rentalDeliveryId, 'del-1');
        expect(r.createdAt, now);
      }

      final change = (await pending()).singleWhere(
        (c) => c.entity == PendingEntity.rentalDeliveryCancellation,
      );
      expect(
        PendingEntity.rentalDeliveryCancellation.wireName,
        'rental_delivery_cancellation',
      );
      expect(change.entityId, 'del-1');
      expect(change.payload, {
        'rentalDeliveryId': 'del-1',
        'cancelledAt': now.toIso8601String(),
        'reason': 'mal cargada',
      });
    });

    test('cancelling twice changes nothing more', () async {
      await deliver();
      await cancelUseCase().execute('del-1');
      await cancelUseCase().execute('del-1');

      expect(await units(), 4);
      expect(await stock(), 10);
      final cancellations = [
        for (final c in await pending())
          if (c.entity == PendingEntity.rentalDeliveryCancellation) c,
      ];
      expect(cancellations, hasLength(1));
    });

    test('a delivery of another day or unknown is refused and changes '
        'nothing', () async {
      await deliver();

      await expectLater(
        cancelUseCase(at: DateTime(2026, 11, 30, 9)).execute('del-1'),
        throwsA(
          isA<ValidationFailure>().having(
            (f) => f.message,
            'message',
            'Solo se pueden anular las entregas de hoy.',
          ),
        ),
      );
      await expectLater(
        cancelUseCase().execute('nope'),
        throwsA(isA<NotFoundFailure>()),
      );

      expect(
        (await db.select(db.rentalDeliveryTable).getSingle()).cancelledAt,
        isNull,
      );
      expect(await units(), 1);
      expect(await stock(), 7);
    });
  });

  group('pending units in favor', () {
    test('a pending delivery takes its units off the server balance', () async {
      await deliver();
      final credits = ProductCredits(db);

      expect(await credits.pendingDelta('c-1', 'water'), -3);
      // The server still counts 4: the pull keeps the local 1.
      await credits.reconcile('c-1', 'water', 4);
      expect(await units(), 1);
    });

    test('a pending cancellation of a delivery the server took gives its '
        'units back', () async {
      await deliver();
      final queue = DriftPendingChangeRepository(db);
      await queue.markSent([for (final c in await queue.getPending()) c.id]);
      await cancelUseCase().execute('del-1');
      final credits = ProductCredits(db);

      expect(await credits.pendingDelta('c-1', 'water'), 3);
      // The server took the delivery (1 left) but not its cancellation.
      await credits.reconcile('c-1', 'water', 1);
      expect(await units(), 4);
    });

    test('a pending cancellation of a sent delivery leaves its containers '
        'out of custody', () async {
      await deliver();
      final queue = DriftPendingChangeRepository(db);
      await queue.markSent([for (final c in await queue.getPending()) c.id]);
      await cancelUseCase().execute('del-1');

      // The server still counts the 3 delivered and 2 returned.
      await Custody(db).reconcile('c-1', bidon, 1);
      expect((await custody())[bidon], 0);
    });
  });

  test('the sync push leaves rental deliveries pending while no pusher '
      'sends them', () async {
    await deliver();
    await cancelUseCase().execute('del-1');
    final adapter = FakeHttpAdapter(
      (options) => FakeHttpAdapter.json(200, {
        'data': {'container_movements': []},
      }),
    );
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = adapter;
    final engine = SyncEngine(dio: dio, db: db, sync: SyncService(dio, db));
    addTearDown(engine.dispose);

    await engine.push();

    final entities = [for (final c in await pending()) c.entity];
    expect(
      entities,
      containsAll([
        PendingEntity.rentalDelivery,
        PendingEntity.rentalDeliveryCancellation,
      ]),
    );
  });
}
