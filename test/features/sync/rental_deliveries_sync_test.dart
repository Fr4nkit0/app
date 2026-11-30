import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/rentals/data/repositories/drift_rental_delivery.repository.dart';
import 'package:app/features/rentals/data/repositories/product_credits.dart';
import 'package:app/features/rentals/domain/models/rental_delivery.dart';
import 'package:app/features/rentals/domain/usecases/cancel_rental_delivery.usecase.dart';
import 'package:app/features/rentals/domain/usecases/register_rental_delivery.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/pull/pull_applier.dart' show dateOnly;
import 'package:app/features/sync/push/container_movement_pusher.dart';
import 'package:app/features/sync/push/rental_delivery_pusher.dart';
import 'package:app/features/sync/push/sale_cancellation_pusher.dart'
    show cancellationUuid;
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';

import '../../support/fake_http_adapter.dart';

typedef Json = Map<String, dynamic>;

/// The server answers each pushed record with the id in [serverIds] (or a
/// new one), unless [answer] says otherwise; a record [answer] maps to
/// null goes unanswered. The bootstrap answers [day], the pull [pullRows].
class _FakeServer {
  final List<Json> pushBodies = [];
  final Map<String, int> serverIds = {};
  Json? Function(String entity, Json record)? answer;
  Json day = const {};
  Map<String, List<Json>> pullRows = {};
  int _nextId = 900;

  Future<ResponseBody> handle(RequestOptions options) async {
    if (options.path == '/sync/bootstrap') {
      return FakeHttpAdapter.json(200, day);
    }
    if (options.path == '/sync/pull') {
      return FakeHttpAdapter.json(200, {
        'data': pullRows,
        'meta': {
          'page': 1,
          'per_page': 200,
          'is_last_page': true,
          'until': '2026-11-29T23:00:00+00:00',
          'cursor': '2026-11-29T22:59:55+00:00',
        },
        'message': null,
      });
    }
    final body = Map<String, dynamic>.from(options.data as Map);
    pushBodies.add(body);
    return FakeHttpAdapter.json(200, {
      'data': {
        for (final MapEntry(key: entity, value: records) in body.entries)
          entity: [
            for (final r in records as List)
              ?(answer ?? accept)(entity, Map<String, dynamic>.from(r as Map)),
          ],
      },
      'message': null,
    });
  }

  Json accept(String entity, Json record) => {
    'uuid': record['uuid'],
    'status': 'accepted',
    'server_id': serverIds[record['uuid']] ?? ++_nextId,
    'review_reasons': const [],
  };
}

Json _rejected(Json record, String error) => {
  'uuid': record['uuid'],
  'status': 'rejected',
  'server_id': null,
  'review_reasons': const [],
  'error': error,
  'code': null,
};

/// Today's route for customer 12 (`c-1` on the device), who holds
/// [custody] jugs on the server.
Json _day(
  String date, {
  int custody = 5,
  List<Json>? rentalDeliveries,
  List<Json> movements = const [],
}) => {
  'data': {
    'route': {'id': 7, 'date': date, 'status': 'IN_PROGRESS'},
    'stops': [
      {'id': 72, 'route_id': 7, 'customer_id': 12, 'status': 'FINISHED'},
    ],
    'customers': [
      {
        'id': 12,
        'client_uuid': 'c-1',
        'name': 'Kiosco Norte',
        'balance': {'current_balance': '0.00'},
        'container_balances': [
          {'container_type_id': 1, 'balance': custody},
        ],
      },
    ],
    'products': [
      {'id': 21, 'name': 'Agua 20L', 'price': '1200.00'},
    ],
    'truck_inventory': [
      {'id': 90, 'route_id': 7, 'product_id': 21, 'current_quantity': 10},
    ],
    'container_types': [
      {'id': 1, 'code': 'BIDON_20L', 'description': 'Bidón 20L'},
    ],
    'payment_methods': [
      {'id': 5, 'code': 'CASH', 'name': 'Efectivo'},
    ],
    'visits': const [],
    'sales': const [],
    'rental_deliveries': ?rentalDeliveries,
    'payments': const [],
    'container_movements': movements,
    'server_time': '${date}T12:00:00+00:00',
  },
  'message': null,
};

Json _movement({
  required int id,
  String? clientUuid,
  required String type,
  required int quantity,
  int? rentalDeliveryId,
  int? reverses,
  required String date,
}) => {
  'id': id,
  'client_uuid': clientUuid,
  'customer_id': 12,
  'visit_id': null,
  'sale_id': null,
  'rental_delivery_id': ?rentalDeliveryId,
  'container_type_id': 1,
  'movement_type': type,
  'quantity': quantity,
  'direction': type == 'DELIVERED' ? 1 : -1,
  'reverses_movement_id': reverses,
  'created_at': '${date}T13:10:00.000000Z',
};

/// Contract S5: rental deliveries and their cancellations travel to the
/// server, and the bootstrap and the pull bring them back.
void main() {
  late AppDatabase db;
  late _FakeServer server;
  late Dio dio;
  late SyncService sync;
  late SyncEngine engine;
  late PendingChangeRepository queue;

  // Whole seconds: the database stores dates at that precision.
  final now = DateTime.fromMillisecondsSinceEpoch(
    DateTime.now().millisecondsSinceEpoch ~/ 1000 * 1000,
  );
  final today = dateOnly(now);
  // Delivers 3 jugs and takes 1 back with the rental delivery.
  const withDelivery = 'm-rd';

  late String stopId;
  late String waterId;

  SyncEngine engineWith({required bool rentalDeliveries}) => SyncEngine(
    dio: dio,
    db: db,
    sync: sync,
    now: () => now,
    rentalDeliveries: rentalDeliveries,
  );

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    server = _FakeServer();
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = FakeHttpAdapter(server.handle);
    sync = SyncService(dio, db, today: () => now, rentalDeliveries: true);
    engine = engineWith(rentalDeliveries: true);
    queue = DriftPendingChangeRepository(db);

    server.day = _day(today);
    await sync.bootstrap();
    stopId = (await db.select(db.routeStopTable).getSingle()).routeStopId;
    waterId = (await db.select(db.productTable).getSingle()).productId;
    server.serverIds.addAll({
      'rd-1': 701,
      withDelivery: 801,
      ContainerMovementPusher.returnUuid(withDelivery): 802,
    });
  });
  tearDown(() => db.close());

  ContainerMovement movement(
    String id, {
    int delivered = 0,
    int returned = 0,
    String? visitId,
  }) => ContainerMovement(
    id: id,
    customerId: 'c-1',
    containerType: 'BIDON_20L',
    deliveredQuantity: delivered,
    returnedQuantity: returned,
    createdAt: now,
    visitId: visitId ?? stopId,
  );

  Future<void> deliver({String id = 'rd-1', String? visitId}) =>
      RegisterRentalDeliveryUseCase(
        repository: DriftRentalDeliveryRepository(db),
        inventory: DriftInventoryRepository(db),
        transaction: driftTransactionRunner(db),
      ).execute(
        RentalDelivery(
          id: id,
          customerId: 'c-1',
          date: now,
          visitId: visitId ?? stopId,
          notes: 'Alquiler',
          lines: [RentalDeliveryLine(productId: waterId, quantity: 3)],
        ),
        containerMovements: [
          movement(
            id == 'rd-1' ? withDelivery : 'm-$id',
            delivered: 3,
            returned: 1,
            visitId: visitId,
          ),
        ],
      );

  Future<void> cancel({String id = 'rd-1'}) => CancelRentalDeliveryUseCase(
    repository: DriftRentalDeliveryRepository(db),
    inventory: DriftInventoryRepository(db),
    transaction: driftTransactionRunner(db),
    now: () => now,
  ).execute(id, reason: 'Error');

  List<Json> sent(String entity) => [
    for (final r in (server.pushBodies.last[entity] as List? ?? const []))
      Map<String, dynamic>.from(r as Map),
  ];

  Future<int> units() async =>
      (await (db.select(
            db.customerProductCreditTable,
          )..where((t) => t.productId.equals(waterId))).getSingleOrNull())
          ?.balance ??
      0;

  Future<int> stock() async => (await (db.select(
    db.productTable,
  )..where((t) => t.productId.equals(waterId))).getSingle()).stock;

  Future<int> custody() async =>
      (await db.select(db.customerContainerBalanceTable).getSingle()).quantity;

  Future<RentalDeliveryTableData> deliveryRow([String id = 'rd-1']) =>
      (db.select(
        db.rentalDeliveryTable,
      )..where((t) => t.rentalDeliveryId.equals(id))).getSingle();

  Future<List<PendingChangeTableData>> queued(PendingEntity entity) =>
      (db.select(
        db.pendingChangeTable,
      )..where((t) => t.entity.equals(entity.wireName))).get();

  group('push order', () {
    test('rental deliveries go after the rental starts and the visits and '
        'before the container movements; their cancellations after the '
        'container movements', () {
      final names = [
        for (final p in SyncEngine.defaultPushers(
          db,
          rentalSubscription: true,
          rentalDeliveries: true,
        ))
          p.wireKey,
      ];
      final deliveries = names.indexOf('rental_deliveries');
      expect(deliveries, greaterThan(names.indexOf('customer_rental_starts')));
      expect(deliveries, greaterThan(names.indexOf('visits')));
      expect(deliveries, lessThan(names.indexOf('container_movements')));
      expect(
        names.indexOf('rental_delivery_cancellations'),
        greaterThan(names.indexOf('container_movements')),
      );
    });

    test('with the flag off neither is pushed', () {
      for (final rentalSubscription in [false, true]) {
        final names = [
          for (final p in SyncEngine.defaultPushers(
            db,
            rentalSubscription: rentalSubscription,
          ))
            p.wireKey,
        ];
        expect(names, isNot(contains('rental_deliveries')));
        expect(names, isNot(contains('rental_delivery_cancellations')));
      }
    });
  });

  group('pushing a rental delivery', () {
    test('sends it with its lines by server id, and both halves of its '
        'movement reference it by uuid in the same request, never a '
        'sale', () async {
      await deliver();

      await engine.push();

      expect(server.pushBodies.single.keys.toList(), [
        'rental_deliveries',
        'container_movements',
      ]);
      expect(sent('rental_deliveries').single, {
        'uuid': 'rd-1',
        'customer_id': 12,
        'date': now.toUtc().toIso8601String(),
        'notes': 'Alquiler',
        'details': [
          {'product_id': 21, 'quantity': 3},
        ],
      });
      final movements = {
        for (final m in sent('container_movements')) m['uuid']: m,
      };
      expect(movements.keys, {
        withDelivery,
        ContainerMovementPusher.returnUuid(withDelivery),
      });
      for (final m in movements.values) {
        expect(m['rental_delivery_uuid'], 'rd-1');
        expect(m.containsKey('rental_delivery_id'), isFalse);
        expect(m.containsKey('sale_id'), isFalse);
        expect(m.containsKey('sale_uuid'), isFalse);
      }
      expect(await queue.countPending(), 0);
      expect((await deliveryRow()).serverId, 701);
    });

    test('a delivery the server already has is referenced by its id', () async {
      await deliver();
      server.answer = (entity, r) =>
          entity == 'container_movements' ? null : server.accept(entity, r);
      await engine.push();
      server.answer = null;

      await engine.push();

      expect(server.pushBodies.last.keys.toList(), ['container_movements']);
      for (final m in sent('container_movements')) {
        expect(m['rental_delivery_id'], 701);
        expect(m.containsKey('rental_delivery_uuid'), isFalse);
        expect(m.containsKey('sale_id'), isFalse);
      }
    });

    test('carries its recorded visit and the customer uuid while the '
        'customer has no server id', () async {
      await db
          .into(db.customerTable)
          .insert(
            CustomerTableCompanion.insert(
              customerId: const drift.Value('c-new'),
              name: 'Nuevo',
            ),
          );
      await db
          .into(db.visitTable)
          .insert(
            VisitTableCompanion.insert(
              visitId: const drift.Value('v-1'),
              routeStopId: stopId,
              customerId: 'c-new',
              visitType: 'DELIVERY',
              arrived_at: now,
            ),
          );
      await DriftRentalDeliveryRepository(db).saveDelivery(
        RentalDelivery(
          id: 'rd-2',
          customerId: 'c-new',
          date: now,
          visitId: stopId,
          lines: [RentalDeliveryLine(productId: waterId, quantity: 1)],
        ),
      );
      final changes = [
        for (final c in await queue.getPending())
          if (c.entity == PendingEntity.rentalDelivery) c,
      ];

      final plan = await RentalDeliveryPusher(
        db,
        today: () => now,
      ).plan(changes);

      expect(plan.records.single.body, {
        'uuid': 'rd-2',
        'customer_uuid': 'c-new',
        'visit_uuid': 'v-1',
        'date': now.toUtc().toIso8601String(),
        'notes': null,
        'details': [
          {'product_id': 21, 'quantity': 1},
        ],
      });
    });

    test('merges the lines of the same product so no product_id '
        'repeats', () async {
      await DriftRentalDeliveryRepository(db).saveDelivery(
        RentalDelivery(
          id: 'rd-1',
          customerId: 'c-1',
          date: now,
          lines: [
            RentalDeliveryLine(productId: waterId, quantity: 2),
            RentalDeliveryLine(productId: waterId, quantity: 1),
          ],
        ),
      );

      await engine.push();

      expect(sent('rental_deliveries').single['details'], [
        {'product_id': 21, 'quantity': 3},
      ]);
    });

    test('a product without a server id is rejected on the device and '
        'gives the units in favor and the truck stock back', () async {
      await db
          .into(db.productTable)
          .insert(
            ProductTableCompanion.insert(
              productId: const drift.Value('local'),
              name: 'Soda nueva',
              price: 400,
            ),
          );
      await DriftRentalDeliveryRepository(db).saveDelivery(
        RentalDelivery(
          id: 'rd-1',
          customerId: 'c-1',
          date: now,
          lines: [RentalDeliveryLine(productId: waterId, quantity: 3)],
        ),
      );
      await db
          .into(db.rentalDeliveryLineTable)
          .insert(
            RentalDeliveryLineTableCompanion.insert(
              rentalDeliveryId: 'rd-1',
              productId: 'local',
              quantity: 1,
            ),
          );
      expect((await units(), await stock()), (-3, 7));

      await engine.push();

      expect(server.pushBodies, isEmpty);
      final change = (await queued(PendingEntity.rentalDelivery)).single;
      expect(change.status, PendingStatus.rejected.wireName);
      expect(
        change.rejectionReason,
        'Producto desconocido: Soda nueva. Sincronizá el catálogo primero.',
      );
      expect((await units(), await stock()), (0, 10));
    });

    test('a delivery no longer on the device is rejected', () async {
      await queue.enqueue(
        entity: PendingEntity.rentalDelivery,
        entityId: 'gone',
        action: PendingAction.insert,
      );

      await engine.push();

      final change = (await queued(PendingEntity.rentalDelivery)).single;
      expect(change.status, PendingStatus.rejected.wireName);
      expect(change.rejectionReason, RentalDeliveryPusher.missing);
      expect(
        RentalDeliveryPusher.missing,
        'La entrega ya no existe en el dispositivo.',
      );
    });

    test('a rejection by the server gives the units in favor and the truck '
        'stock back and keeps the reason', () async {
      await deliver();
      expect((await units(), await stock()), (-3, 7));
      server.answer = (entity, r) => entity == 'rental_deliveries'
          ? _rejected(r, 'The visit belongs to another customer.')
          : server.accept(entity, r);

      await engine.push();

      final change = (await queued(PendingEntity.rentalDelivery)).single;
      expect(change.status, PendingStatus.rejected.wireName);
      expect(change.rejectionReason, 'The visit belongs to another customer.');
      expect((await units(), await stock()), (0, 10));
      expect((await deliveryRow()).serverId, isNull);
    });

    test('accepted for review it is settled with its server id', () async {
      await deliver();
      server.answer = (entity, r) => {
        ...server.accept(entity, r),
        if (entity == 'rental_deliveries')
          'review_reasons': [
            'Rental delivery takes more units than the customer has.',
          ],
      };

      await engine.push();

      expect(await queue.countPending(), 0);
      expect((await deliveryRow()).serverId, 701);
      expect((await units(), await stock()), (-3, 7));
    });

    test('waits for its open visit, held by the stop in the status', () async {
      final routeId = (await db.select(db.routeTable).getSingle()).routeId;
      await db
          .into(db.routeStopTable)
          .insert(
            RouteStopTableCompanion.insert(
              routeStopId: const drift.Value('s-open'),
              routeId: routeId,
              customerId: 'c-1',
              sequence: 2,
              scheduledAt: now,
            ),
          );
      await deliver(visitId: 's-open');
      await cancel();

      await engine.push();

      expect(server.pushBodies, isEmpty);
      final status = await engine.status();
      // The delivery, its cancellation and its movement.
      expect(status.pendingCount, 3);
      expect(status.heldCount, 3);
      expect(status.heldStopIds, {'s-open'});
    });

    test('with the flag off nothing new is sent: the movement travels as '
        'today, without any rental delivery reference', () async {
      await deliver();

      await engineWith(rentalDeliveries: false).push();

      expect(server.pushBodies.single.keys.toList(), ['container_movements']);
      for (final m in sent('container_movements')) {
        expect(m.keys.where((k) => k.startsWith('rental_delivery')), isEmpty);
        expect(m.containsKey('sale_uuid'), isFalse);
      }
      expect(
        (await queued(PendingEntity.rentalDelivery)).single.status,
        PendingStatus.pending.wireName,
      );
    });
  });

  group('pushing a cancellation', () {
    test('of a delivery the server has references it by id, with no '
        'container movement: the server reverses them', () async {
      await deliver();
      await engine.push();
      await cancel();
      expect(await custody(), 5);

      await engine.push();

      expect(server.pushBodies.last.keys.toList(), [
        'rental_delivery_cancellations',
      ]);
      final change = (await queued(
        PendingEntity.rentalDeliveryCancellation,
      )).single;
      expect(sent('rental_delivery_cancellations').single, {
        'uuid': cancellationUuid(
          'rental_delivery',
          'rd-1',
          change.pendingChangeId,
        ),
        'rental_delivery_id': 701,
        'cancelled_at': now.toUtc().toIso8601String(),
        'reason': 'Error',
      });
      expect(await queue.countPending(), 0);
    });

    test('travels after the movements, by uuid, when the delivery goes in '
        'the same request', () async {
      await deliver();
      await cancel();

      await engine.push();

      expect(server.pushBodies.single.keys.toList(), [
        'rental_deliveries',
        'container_movements',
        'rental_delivery_cancellations',
      ]);
      final cancellation = sent('rental_delivery_cancellations').single;
      expect(cancellation['rental_delivery_uuid'], 'rd-1');
      expect(cancellation.containsKey('rental_delivery_id'), isFalse);
    });

    test('rejected, the delivery counts again: units in favor, truck stock '
        'and custody', () async {
      await deliver();
      await engine.push();
      await cancel();
      expect((await units(), await stock(), await custody()), (0, 10, 5));
      server.answer = (entity, r) => _rejected(
        r,
        'The rental delivery reference does not match any record.',
      );

      await engine.push();

      expect((await units(), await stock(), await custody()), (-3, 7, 7));
      expect((await deliveryRow()).cancelledAt, isNull);
      final rows = await db.select(db.containerMovementTable).get();
      expect(rows.map((m) => m.containerMovementId), [withDelivery]);
      final change = (await queued(
        PendingEntity.rentalDeliveryCancellation,
      )).single;
      expect(
        change.rejectionReason,
        'The rental delivery reference does not match any record.',
      );
    });

    test('a delivery rejected after it was cancelled gives nothing back '
        'twice, and its rejected cancellation takes nothing again', () async {
      await deliver();
      await cancel();
      server.answer = (entity, r) => entity == 'container_movements'
          ? server.accept(entity, r)
          : _rejected(r, 'The customer reference does not match any record.');

      await engine.push();

      expect((await units(), await stock()), (0, 10));
    });
  });

  group('bootstrap', () {
    Json delivery({
      int id = 701,
      String? clientUuid = 'rd-x',
      String? cancelledAt,
    }) => {
      'id': id,
      'client_uuid': clientUuid,
      'customer_id': 12,
      'visit_id': null,
      'date': now.toUtc().toIso8601String(),
      'notes': 'Entrega',
      'cancelled_at': cancelledAt,
      'details': [
        {'product_id': 21, 'quantity': 3},
      ],
    };

    test('stores today\'s deliveries, cancelled included, and links the '
        'movements made with them, moving no units or stock', () async {
      server.day = _day(
        today,
        rentalDeliveries: [
          delivery(),
          delivery(
            id: 702,
            clientUuid: null,
            cancelledAt: now.toUtc().toIso8601String(),
          ),
        ],
        movements: [
          _movement(
            id: 801,
            clientUuid: 'm-x',
            type: 'DELIVERED',
            quantity: 3,
            rentalDeliveryId: 701,
            date: today,
          ),
        ],
      );

      await sync.bootstrap();

      final rows = await (db.select(
        db.rentalDeliveryTable,
      )..orderBy([(t) => drift.OrderingTerm.asc(t.serverId)])).get();
      expect(rows.map((r) => r.serverId), [701, 702]);
      final stored = rows.first;
      expect(stored.rentalDeliveryId, 'rd-x');
      expect(stored.customerId, 'c-1');
      expect(stored.notes, 'Entrega');
      expect(stored.deliveryDate, now);
      expect(stored.cancelledAt, isNull);
      expect(rows.last.cancelledAt, now);
      final lines = await (db.select(
        db.rentalDeliveryLineTable,
      )..where((t) => t.rentalDeliveryId.equals('rd-x'))).get();
      expect(lines.map((l) => (l.productId, l.quantity)), [(waterId, 3)]);
      final m = await db.select(db.containerMovementTable).getSingle();
      expect(m.rentalDeliveryId, 'rd-x');
      expect(m.saleId, isNull);
      expect((await units(), await stock(), await custody()), (0, 10, 5));
      expect(await queue.countPending(), 0);
    });

    test('a delivery already on the device keeps its rows and only takes '
        'the server id', () async {
      await deliver();
      server.day = _day(
        today,
        custody: 5,
        rentalDeliveries: [delivery(clientUuid: 'rd-1')],
      );

      await sync.bootstrap();

      final rows = await db.select(db.rentalDeliveryTable).get();
      expect(rows.single.rentalDeliveryId, 'rd-1');
      expect(rows.single.serverId, 701);
      expect(rows.single.notes, 'Alquiler');
      expect(await db.select(db.rentalDeliveryLineTable).get(), hasLength(1));
    });

    test('with the flag off the new keys are ignored', () async {
      server.day = _day(
        today,
        rentalDeliveries: [delivery()],
        movements: [
          _movement(
            id: 801,
            clientUuid: 'm-x',
            type: 'DELIVERED',
            quantity: 3,
            rentalDeliveryId: 701,
            date: today,
          ),
        ],
      );

      await SyncService(dio, db, today: () => now).bootstrap();

      expect(await db.select(db.rentalDeliveryTable).get(), isEmpty);
      final m = await db.select(db.containerMovementTable).getSingle();
      expect(m.rentalDeliveryId, isNull);
    });
  });

  group('pull', () {
    Json event({bool byAdmin = true}) => {
      'rental_delivery_id': 701,
      'client_uuid': 'rd-1',
      'cancelled_at': now.toUtc().toIso8601String(),
      'reason': 'Anulada por la oficina',
      'cancelled_by_admin': byAdmin,
    };

    test('a cancellation by the office reverses the delivery like a '
        'cancelled sale, queues nothing, and a re-sent event changes '
        'nothing', () async {
      await deliver();
      await engine.push();
      expect((await units(), await stock(), await custody()), (-3, 7, 7));
      server.pullRows = {
        'rental_delivery_cancellations': [event()],
      };

      await sync.pull();
      await sync.pull();

      final row = await deliveryRow();
      expect(row.cancelledAt, now);
      expect(row.cancellationReason, 'Anulada por la oficina');
      expect((await units(), await stock(), await custody()), (0, 10, 5));
      final reversals = [
        for (final m in await db.select(db.containerMovementTable).get())
          if (m.reversesMovementId != null) m,
      ];
      expect(reversals.single.reversesMovementId, withDelivery);
      expect(reversals.single.rentalDeliveryId, 'rd-1');
      expect(await queue.countPending(), 0);
    });

    test('settles a local cancellation the server already holds', () async {
      await deliver();
      await engine.push();
      await cancel();
      server.pullRows = {
        'rental_delivery_cancellations': [event(byAdmin: false)],
      };

      await sync.pull();

      expect(await queue.countPending(), 0);
      expect((await units(), await stock()), (0, 10));
    });

    test('with the flag off the event is ignored', () async {
      await deliver();
      await engine.push();
      server.pullRows = {
        'rental_delivery_cancellations': [event()],
      };

      await SyncService(dio, db, today: () => now).pull();

      expect((await deliveryRow()).cancelledAt, isNull);
      expect((await units(), await stock()), (-3, 7));
    });

    test('a pending delivery keeps the truck stock it took over the '
        'downloaded route inventory', () async {
      await deliver();
      server.pullRows = {
        'route_inventories': [
          {'id': 90, 'route_id': 7, 'product_id': 21, 'current_quantity': 10},
        ],
      };

      await sync.pull();

      expect(await stock(), 7);
    });
  });
  group('verification regressions', () {
    Future<(int, int, int)> state() async =>
        (await units(), await stock(), await custody());
    Json credits(int balance, int lastMovement) => {
      'id': 55,
      'customer_id': 12,
      'product_id': 21,
      'balance': balance,
      'last_movement_id': lastMovement,
    };
    SyncService rentalSync() => SyncService(
      dio,
      db,
      today: () => now,
      rentalSubscription: true,
      rentalDeliveries: true,
    );

    for (final dismissed in [false, true]) {
      test('P1 a delivery the server rejected cannot be cancelled'
          '${dismissed ? ' once its notice is dismissed' : ''}: its units '
          'and stock were given back once', () async {
        await deliver();
        server.answer = (entity, r) =>
            entity == 'rental_deliveries' || entity == 'container_movements'
            ? _rejected(r, 'The visit belongs to another customer.')
            : server.accept(entity, r);
        await engine.push();
        expect(await state(), (0, 10, 7));
        if (dismissed) {
          await (db.update(db.pendingChangeTable)..where(
                (t) => t.entity.equals(PendingEntity.rentalDelivery.wireName),
              ))
              .write(
                PendingChangeTableCompanion(
                  status: drift.Value(PendingStatus.dismissed.wireName),
                ),
              );
        }

        await expectLater(
          cancel(),
          throwsA(
            isA<ValidationFailure>().having(
              (f) => f.message,
              'message',
              'La entrega fue rechazada por el servidor: no se puede anular.',
            ),
          ),
        );

        expect(await state(), (0, 10, 7));
        expect((await deliveryRow()).cancelledAt, isNull);
        expect(await queued(PendingEntity.rentalDeliveryCancellation), isEmpty);
        expect(await ProductCredits(db).pendingDelta('c-1', waterId), 0);
        server.pullRows = {
          'customer_product_credits': [credits(0, 1)],
        };
        await sync.pull();
        expect((await units(), await stock()), (0, 10));
      });
    }

    test('P2 a bootstrap keeps the truck stock taken by a pending '
        'delivery', () async {
      await deliver();
      server.day = _day(today);

      await sync.bootstrap();

      expect(await stock(), 7);
    });

    test('P2b a bootstrap with only an accepted delivery takes the server '
        'stock', () async {
      await deliver();
      await engine.push();
      server.day = _day(today);

      await sync.bootstrap();

      expect(await stock(), 10);
    });

    test('P3 the units in favor through the delivery lifecycle', () async {
      await deliver();
      server.pullRows = {
        'customer_product_credits': [credits(4, 1)],
      };
      await rentalSync().pull();
      final pending = await units();
      await engine.push();
      server.pullRows = {
        'customer_product_credits': [credits(1, 2)],
      };
      await rentalSync().pull();
      final accepted = await units();
      await cancel();
      server.pullRows = {
        'customer_product_credits': [credits(1, 2)],
      };
      await rentalSync().pull();
      final cancelling = await units();
      await engine.push();
      server.pullRows = {
        'customer_product_credits': [credits(4, 3)],
      };
      await rentalSync().pull();
      final cancelled = await units();

      expect([pending, accepted, cancelling, cancelled], [1, 1, 4, 4]);
    });

    test('P3b a delivery and its cancellation both pending net zero on a '
        'pull', () async {
      await deliver();
      await cancel();
      server.pullRows = {
        'customer_product_credits': [credits(4, 1)],
      };

      await rentalSync().pull();

      expect(await units(), 4);
      expect(await ProductCredits(db).pendingDelta('c-1', waterId), 0);
    });

    test('P4 an office cancellation in the same pull as the credits and the '
        'route inventory reverses once', () async {
      await deliver();
      await engine.push();
      server.pullRows = {
        'rental_delivery_cancellations': [
          {
            'rental_delivery_id': 701,
            'client_uuid': 'rd-1',
            'cancelled_at': now.toUtc().toIso8601String(),
            'reason': 'x',
            'cancelled_by_admin': true,
          },
        ],
        'customer_product_credits': [credits(4, 9)],
        'route_inventories': [
          {'id': 90, 'route_id': 7, 'product_id': 21, 'current_quantity': 10},
        ],
      };

      await rentalSync().pull();
      await rentalSync().pull();

      expect(await state(), (4, 10, 5));
      expect(await queue.countPending(), 0);
    });

    test('P5 an accepted cancellation, then a bootstrap with the server '
        'reversals, counts custody once', () async {
      await deliver();
      await engine.push();
      await cancel();
      await engine.push();
      expect(await queue.countPending(), 0);
      server.day = _day(
        today,
        custody: 5,
        rentalDeliveries: [
          {
            'id': 701,
            'client_uuid': 'rd-1',
            'customer_id': 12,
            'visit_id': 72,
            'date': now.toUtc().toIso8601String(),
            'notes': 'Alquiler',
            'cancelled_at': now.toUtc().toIso8601String(),
            'details': [
              {'product_id': 21, 'quantity': 3},
            ],
          },
        ],
        movements: [
          _movement(
            id: 801,
            clientUuid: withDelivery,
            type: 'DELIVERED',
            quantity: 3,
            rentalDeliveryId: 701,
            date: today,
          ),
          _movement(
            id: 802,
            clientUuid: ContainerMovementPusher.returnUuid(withDelivery),
            type: 'RETURNED',
            quantity: 1,
            rentalDeliveryId: 701,
            date: today,
          ),
          _movement(
            id: 804,
            type: 'RETURNED',
            quantity: 3,
            rentalDeliveryId: 701,
            reverses: 801,
            date: today,
          ),
          _movement(
            id: 805,
            type: 'DELIVERED',
            quantity: 1,
            rentalDeliveryId: 701,
            reverses: 802,
            date: today,
          ),
        ],
      );

      await sync.bootstrap();
      await sync.bootstrap();

      final rows = await db.select(db.containerMovementTable).get();
      expect(await custody(), 5);
      expect(rows.fold<int>(0, (s, m) => s + m.deliveredQuantity), 0);
      expect(rows.fold<int>(0, (s, m) => s + m.returnedQuantity), 0);
      expect((await units(), await stock()), (0, 10));
    });
  });
}
