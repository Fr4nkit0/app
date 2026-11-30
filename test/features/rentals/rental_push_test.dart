import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/presentation/rejection_message.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/domain/models/rental_end_reason.dart';
import 'package:app/features/rentals/domain/usecases/end_rental.usecase.dart';
import 'package:app/features/sales/data/repositories/drift.sale.repository.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/push/container_movement_pusher.dart';
import 'package:app/features/sync/push/customer_rental_ending_pusher.dart';
import 'package:app/features/sync/push/entity_pusher.dart';
import 'package:app/features/sync/push/sale_pusher.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';

import '../../support/fake_http_adapter.dart';

void main() {
  late AppDatabase db;
  final soldAt = DateTime.utc(2026, 11, 28, 12, 30);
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
              stock: const drift.Value(10),
              isRental: drift.Value(rental),
              serverId: drift.Value(serverId),
            ),
          );
    }
    await db
        .into(db.customerProductCreditTable)
        .insert(
          CustomerProductCreditTableCompanion.insert(
            customerId: 'c-1',
            productId: 'water',
            balance: const drift.Value(2),
            serverId: const drift.Value(70),
          ),
        );
  });
  tearDown(() => db.close());

  RegisterSaleUseCase registerSale() => RegisterSaleUseCase(
    saleRepo: DriftSaleRepository(db),
    paymentRepo: DriftPaymentRepository(db),
    inventoryRepo: DriftInventoryRepository(db),
    transaction: driftTransactionRunner(db),
  );

  /// 3 Bidón 20L with 2 taken from the units in favor: 6500 charged.
  Future<void> sellWithPrepaid() => registerSale().execute(
    Sale(
      id: 'sale-1',
      customer: customer,
      items: const [SaleItem(product: water, quantity: 3, prepaidQuantity: 2)],
      total: 6500,
      paymentMethod: PaymentMethod.cash,
      date: soldAt,
    ),
  );

  Future<List<PendingChange>> pending() =>
      DriftPendingChangeRepository(db).getPending();

  group('a sale with prepaid units', () {
    test('discounts the local units and the full quantity of stock', () async {
      await sellWithPrepaid();

      final credit = await db.select(db.customerProductCreditTable).getSingle();
      expect(credit.balance, 0);
      final line = await db.select(db.saleItemTable).getSingle();
      expect(line.quantity, 3);
      expect(line.prepaidQuantity, 2);
      expect(line.subtotal, 6500);
      final product = await (db.select(
        db.productTable,
      )..where((t) => t.productId.equals('water'))).getSingle();
      expect(product.stock, 7);
    });

    test('pushes prepaid_quantity only with the flag on', () async {
      await sellWithPrepaid();
      final changes = [
        for (final c in await pending())
          if (c.entity == PendingEntity.sale) c,
      ];

      final on = await SalePusher(db, rentalSubscription: true).plan(changes);
      final onDetail =
          (on.records.single.body['details'] as List).single as Map;
      expect(on.records.single.body['total'], 6500);
      expect(onDetail['quantity'], 3);
      expect(onDetail['unit_price'], 6500);
      expect(onDetail['prepaid_quantity'], 2);

      final off = await SalePusher(db).plan(changes);
      final offDetail =
          (off.records.single.body['details'] as List).single as Map;
      expect(offDetail.containsKey('prepaid_quantity'), isFalse);
    });

    test('a sale without prepaid units sends prepaid_quantity 0 with the '
        'flag on and nothing with it off', () async {
      await registerSale().execute(
        Sale(
          id: 'sale-2',
          customer: customer,
          items: const [SaleItem(product: water, quantity: 1)],
          total: 6500,
          paymentMethod: PaymentMethod.cash,
          date: soldAt,
        ),
      );
      final changes = [
        for (final c in await pending())
          if (c.entity == PendingEntity.sale) c,
      ];
      final on = await SalePusher(db, rentalSubscription: true).plan(changes);
      expect(
        ((on.records.single.body['details'] as List).single
            as Map)['prepaid_quantity'],
        0,
      );
      final off = await SalePusher(db).plan(changes);
      expect(
        ((off.records.single.body['details'] as List).single as Map)
            .containsKey('prepaid_quantity'),
        isFalse,
      );
    });

    test('its rejection gives the units back', () async {
      await sellWithPrepaid();
      await SalePusher(db).applyRejected('sale-1');

      final credit = await db.select(db.customerProductCreditTable).getSingle();
      expect(credit.balance, 2);
    });

    test('its cancellation gives the units back (S6)', () async {
      await sellWithPrepaid();
      final repo = DriftSaleRepository(db);
      final sale = (await repo.findSale('sale-1'))!;
      expect(sale.items.single.prepaidQuantity, 2);
      await repo.cancelSale(sale, at: soldAt, reason: 'Error');

      final credit = await db.select(db.customerProductCreditTable).getSingle();
      expect(credit.balance, 2);
    });
  });

  group('ending a subscription', () {
    setUp(() async {
      // The rental lends the Frío y Calor dispenser (container type 5).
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
      await db
          .into(db.customerRentalTable)
          .insert(
            CustomerRentalTableCompanion.insert(
              rentalId: const drift.Value('rent-1'),
              customerId: 'c-1',
              productId: 'rental',
              startedOn: const drift.Value('2026-11-05'),
              nextChargeOn: const drift.Value('2026-12-05'),
              serverId: const drift.Value(80),
            ),
          );
    });

    final endedAt = DateTime.utc(2026, 11, 28, 15, 4, 5);

    Future<void> end(
      RentalEndReason reason, {
      String? other,
      bool dispenserReturned = false,
      String rentalId = 'rent-1',
    }) =>
        EndRentalUseCase(
          DriftRentalRepository(db),
          inventory: DriftInventoryRepository(db),
          transaction: driftTransactionRunner(db),
          now: () => endedAt,
        ).execute(
          rentalId: rentalId,
          reason: reason,
          otherText: other,
          dispensersReturned: dispenserReturned ? 1 : 0,
        );

    Future<List<ContainerMovementTableData>> movements() =>
        db.select(db.containerMovementTable).get();

    test('"¿Devolvió el dispenser?" yes records a normal return of 1 of the '
        "rental's container type with the ending (S16 c)", () async {
      await end(RentalEndReason.stoppedPaying, dispenserReturned: true);

      final rental = await db.select(db.customerRentalTable).getSingle();
      expect(rental.enabled, isFalse);
      final movement = (await movements()).single;
      expect(movement.customerId, 'c-1');
      expect(movement.containerType, 'FRIO_Y_CALOR');
      expect(movement.deliveredQuantity, 0);
      expect(movement.returnedQuantity, 1);
      expect(movement.saleId, isNull);
      final custody = await db
          .select(db.customerContainerBalanceTable)
          .getSingle();
      expect(custody.containerType, 'FRIO_Y_CALOR');
      expect(custody.quantity, -1);
      expect(
        [for (final c in await pending()) c.entity],
        [PendingEntity.customerRentalEnding, PendingEntity.containerMovement],
      );
      final plan = await ContainerMovementPusher(
        db,
      ).plan([(await pending()).last]);
      expect(plan.records.single.body['movement_type'], 'RETURNED');
      expect(plan.records.single.body['container_type_id'], 5);
      expect(plan.records.single.body['quantity'], 1);
    });

    test('"no" records no container movement', () async {
      await end(RentalEndReason.moved);

      expect(await movements(), isEmpty);
      expect(
        [for (final c in await pending()) c.entity],
        [PendingEntity.customerRentalEnding],
      );
    });

    test(
      'an ending that fails records no return either (one transaction)',
      () async {
        await expectLater(
          end(
            RentalEndReason.moved,
            dispenserReturned: true,
            rentalId: 'missing',
          ),
          throwsA(anything),
        );
        expect(await movements(), isEmpty);
        expect(await pending(), isEmpty);
      },
    );

    test(
      'a rejected ending rolls back only the ending: the return stays',
      () async {
        await end(RentalEndReason.moved, dispenserReturned: true);
        final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
          ..httpClientAdapter = FakeHttpAdapter((options) {
            final body = Map<String, dynamic>.from(options.data as Map);
            final record =
                (body['customer_rental_endings'] as List).single as Map;
            return FakeHttpAdapter.json(200, {
              'data': {
                'customer_rental_endings': [
                  {
                    'uuid': record['uuid'],
                    'status': 'rejected',
                    'server_id': null,
                    'error':
                        'El cliente no tiene un alquiler activo de ese producto.',
                  },
                ],
              },
            });
          });
        await SyncEngine(
          dio: dio,
          db: db,
          sync: SyncService(dio, db),
          pushers: <EntityPusher>[CustomerRentalEndingPusher(db)],
        ).push();

        final rental = await db.select(db.customerRentalTable).getSingle();
        expect(rental.enabled, isTrue);
        expect((await movements()).single.returnedQuantity, 1);
        final movementChange = (await pending()).single;
        expect(movementChange.entity, PendingEntity.containerMovement);
        expect(
          (await db.select(db.customerContainerBalanceTable).getSingle())
              .quantity,
          -1,
        );
      },
    );

    test('marks the local subscription ended and queues the ending', () async {
      await end(RentalEndReason.stoppedPaying);

      final rental = await db.select(db.customerRentalTable).getSingle();
      expect(rental.enabled, isFalse);
      expect(rental.endedAt!.toUtc(), endedAt);
      expect(rental.endReason, 'Dejó de pagar');

      final change = (await pending()).single;
      expect(change.entity, PendingEntity.customerRentalEnding);
      final plan = await CustomerRentalEndingPusher(db).plan([change]);
      final body = plan.records.single.body;
      expect(body['uuid'], plan.records.single.uuid);
      expect(body['customer_id'], 10);
      expect(body['product_id'], 3);
      expect(body['ended_at'], '2026-11-28T15:04:05.000Z');
      expect(body['reason'], 'Dejó de pagar');
      expect(body.keys, {
        'uuid',
        'customer_id',
        'product_id',
        'ended_at',
        'reason',
      });
    });

    test('"Otro" sends the free text and requires it', () async {
      await expectLater(
        end(RentalEndReason.other, other: '  '),
        throwsA(anything),
      );
      expect(await pending(), isEmpty);

      await end(RentalEndReason.other, other: ' Cerró el local ');
      final rental = await db.select(db.customerRentalTable).getSingle();
      expect(rental.endReason, 'Cerró el local');
    });

    test('an ending the server rejects restores the subscription and shows '
        'the reason in Spanish', () async {
      await end(RentalEndReason.moved);

      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
        ..httpClientAdapter = FakeHttpAdapter((options) {
          final body = Map<String, dynamic>.from(options.data as Map);
          final record =
              (body['customer_rental_endings'] as List).single as Map;
          return FakeHttpAdapter.json(200, {
            'data': {
              'customer_rental_endings': [
                {
                  'uuid': record['uuid'],
                  'status': 'rejected',
                  'server_id': null,
                  'error':
                      'The customer has no active subscription of that product.',
                },
              ],
            },
          });
        });
      final engine = SyncEngine(
        dio: dio,
        db: db,
        sync: SyncService(dio, db),
        pushers: <EntityPusher>[CustomerRentalEndingPusher(db)],
      );
      await engine.push();

      final rental = await db.select(db.customerRentalTable).getSingle();
      expect(rental.enabled, isTrue);
      expect(rental.endedAt, isNull);
      expect(rental.endReason, isNull);
      final change = await db.select(db.pendingChangeTable).getSingle();
      expect(change.status, PendingStatus.rejected.wireName);
      expect(
        rejectionMessage(change.rejectionReason!),
        'El cliente no tiene un alquiler activo de ese producto.',
      );
    });

    test('an accepted ending keeps the subscription ended', () async {
      await end(RentalEndReason.stoppedPaying);
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
        ..httpClientAdapter = FakeHttpAdapter((options) {
          final body = Map<String, dynamic>.from(options.data as Map);
          final record =
              (body['customer_rental_endings'] as List).single as Map;
          return FakeHttpAdapter.json(200, {
            'data': {
              'customer_rental_endings': [
                {'uuid': record['uuid'], 'status': 'accepted', 'server_id': 80},
              ],
            },
          });
        });
      await SyncEngine(
        dio: dio,
        db: db,
        sync: SyncService(dio, db),
        pushers: <EntityPusher>[CustomerRentalEndingPusher(db)],
      ).push();

      final rental = await db.select(db.customerRentalTable).getSingle();
      expect(rental.enabled, isFalse);
      expect(rental.endReason, 'Dejó de pagar');
      expect(
        (await db.select(db.pendingChangeTable).getSingle()).status,
        PendingStatus.sent.wireName,
      );
    });

    test('a pull keeps the local ending while it is not sent', () async {
      await end(RentalEndReason.moved);
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
        ..httpClientAdapter = FakeHttpAdapter(
          (_) => FakeHttpAdapter.json(200, {
            'data': {
              'customer_rentals': [
                {
                  'id': 80,
                  'customer_id': 10,
                  'product_id': 3,
                  'started_on': '2026-11-05',
                  'next_charge_on': '2026-12-05',
                  'enabled': true,
                },
              ],
            },
            'meta': {
              'page': 1,
              'is_last_page': true,
              'until': '2026-11-28T16:00:00+00:00',
              'cursor': '2026-11-28T15:59:55+00:00',
            },
          }),
        );
      await SyncService(dio, db, rentalSubscription: true).pull();

      final rental = await db.select(db.customerRentalTable).getSingle();
      expect(rental.enabled, isFalse);
      expect(rental.endReason, 'Se mudó');
    });
  });

  test('the push order puts the rental endings after the payments, only '
      'with the flag on', () {
    final names = [
      for (final p in SyncEngine.defaultPushers(db, rentalSubscription: true))
        p.wireKey,
    ];
    expect(
      names.indexOf('customer_rental_endings'),
      greaterThan(names.indexOf('payments')),
    );
    // Only the charge days (S17 b) go after them.
    expect(names.sublist(names.indexOf('customer_rental_endings') + 1), [
      'customer_rental_schedules',
    ]);
    expect([
      for (final p in SyncEngine.defaultPushers(db)) p.wireKey,
    ], isNot(contains('customer_rental_endings')));
  });
}
