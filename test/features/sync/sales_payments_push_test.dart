import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/route/data/repositories/drift_route_repository.dart';
import 'package:app/features/sales/data/repositories/drift.sale.repository.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';
import 'package:app/features/visits/data/repositories/drift_visit.repository.dart';
import 'package:app/features/visits/domain/models/visit.dart';
import 'package:app/features/visits/domain/models/visit_type.dart';
import 'package:app/features/visits/domain/usecases/complete_visit.usecase.dart';
import 'package:app/features/route/domain/models/stop_status.dart';

import '../../support/fake_http_adapter.dart';

typedef Json = Map<String, dynamic>;

const _entities = [
  'customers',
  'route_stops',
  'visits',
  'container_movements',
  'sales',
  'payments',
];

const _pullEntities = [
  'routes',
  'route_stops',
  'route_inventories',
  'customers',
  'customer_addresses',
  'customer_preferences',
  'customer_agreements',
  'customer_balances',
  'customer_container_balances',
  'products',
  'container_types',
  'payment_methods',
  'visit_outcomes',
];

/// Accepts every pushed record unless [answer] says otherwise, and answers
/// pulls with [pullRows].
class _FakeServer {
  final List<Json> pushBodies = [];
  Json? Function(String entity, Json record)? answer;
  Map<String, List<Json>> pullRows = {};
  int _nextId = 900;

  Future<ResponseBody> handle(RequestOptions options) async {
    if (options.path == '/sync/pull') {
      return FakeHttpAdapter.json(200, {
        'data': {for (final e in _pullEntities) e: pullRows[e] ?? const []},
        'meta': {
          'page': 1,
          'per_page': 200,
          'is_last_page': true,
          'until': '2026-10-19T13:00:00+00:00',
          'cursor': '2026-10-19T12:59:55+00:00',
        },
        'message': null,
      });
    }
    if (options.path != '/sync/push') {
      throw StateError('Unexpected request ${options.path}');
    }
    final body = Map<String, dynamic>.from(options.data as Map);
    pushBodies.add(body);
    return FakeHttpAdapter.json(200, {
      'data': {
        for (final entity in _entities)
          entity: [
            for (final r in (body[entity] as List? ?? const []))
              answer?.call(entity, Map<String, dynamic>.from(r as Map)) ??
                  {
                    'uuid': (r as Map)['uuid'],
                    'status': 'accepted',
                    'server_id': ++_nextId,
                    'review_reason': null,
                  },
          ],
      },
      'message': null,
    });
  }
}

Json _rejected(Json record) => {
  'uuid': record['uuid'],
  'status': 'rejected',
  'server_id': null,
  'review_reason': null,
  'error': 'Invalid record.',
};

String _today() {
  final d = DateTime.now();
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

void main() {
  late AppDatabase db;
  late _FakeServer server;
  late SyncEngine engine;
  late SyncService sync;
  late PendingChangeRepository queue;
  late DriftPaymentRepository payments;
  late RegisterSaleUseCase registerSale;

  final soldAt = DateTime.utc(2026, 10, 19, 12, 30);
  final customer = Customer(
    id: 'c-1',
    name: 'Kiosco Norte',
    addresses: const [],
    preferences: const [],
  );
  // The draft priced it from agreement 31 instead of the list price 1500.
  const water = Product(
    id: 'p-1',
    name: 'Agua 20L',
    unitLabel: '',
    price: 1200,
    agreementId: 31,
  );
  const soda = Product(id: 'p-2', name: 'Soda 2L', unitLabel: '', price: 400);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    server = _FakeServer();
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = FakeHttpAdapter(server.handle);
    sync = SyncService(dio, db);
    engine = SyncEngine(dio: dio, db: db, sync: sync);
    queue = DriftPendingChangeRepository(db);
    payments = DriftPaymentRepository(db);
    registerSale = RegisterSaleUseCase(
      saleRepo: DriftSaleRepository(db),
      paymentRepo: payments,
      inventoryRepo: DriftInventoryRepository(db),
      transaction: driftTransactionRunner(db),
    );

    // A day downloaded from the server: customer 10 owing 1000, stop 70.
    await db.into(db.customerTable).insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-1'),
            name: 'Kiosco Norte',
            serverId: const drift.Value(10),
          ),
        );
    await db.into(db.customerBalanceTable).insert(
          CustomerBalanceTableCompanion.insert(
            customerId: 'c-1',
            currentBalance: const drift.Value(1000),
            serverId: const drift.Value(500),
          ),
        );
    await db.into(db.routeTable).insert(
          RouteTableCompanion.insert(
            routeId: const drift.Value('r-1'),
            route_date: _today(),
            serverId: const drift.Value(7),
          ),
        );
    await db.into(db.routeStopTable).insert(
          RouteStopTableCompanion.insert(
            routeStopId: const drift.Value('s-1'),
            routeId: 'r-1',
            customerId: 'c-1',
            sequence: 1,
            scheduledAt: DateTime.now(),
            serverId: const drift.Value(70),
          ),
        );
    for (final (id, name, serverId) in [
      ('p-1', 'Agua 20L', 21),
      ('p-2', 'Soda 2L', 22),
    ]) {
      await db.into(db.productTable).insert(
            ProductTableCompanion.insert(
              productId: drift.Value(id),
              name: name,
              price: 1500,
              serverId: drift.Value(serverId),
            ),
          );
    }
    await db.into(db.containerTypeTable).insert(
          ContainerTypeTableCompanion.insert(
            id: const drift.Value(3),
            code: 'BIDON_20L',
          ),
        );
    for (final (id, code) in [(5, 'CASH'), (6, 'TRANSFER')]) {
      await db.into(db.paymentMethodTable).insert(
            PaymentMethodTableCompanion.insert(
              id: drift.Value(id),
              code: code,
              name: code,
            ),
          );
    }
  });
  tearDown(() => db.close());

  Future<void> sell({
    String id = 'sale-1',
    PaymentMethod method = PaymentMethod.credit,
    List<SaleItem> items = const [SaleItem(product: water, quantity: 2)],
    String? visitId,
    int? cash,
    int? transfer,
    int debtAmount = 0,
    int creditApplied = 0,
  }) async {
    await registerSale.execute(
      debtAmount: debtAmount,
      Sale(
        id: id,
        customer: customer,
        items: items,
        total: items.fold(0, (sum, i) => sum + i.subtotal),
        paymentMethod: method,
        date: soldAt,
        visitId: visitId,
        cashAmount: cash,
        transferAmount: transfer,
        creditApplied: creditApplied,
      ),
    );
  }

  /// The downloaded account of customer c-1 at [balance] instead.
  Future<void> startAt(int balance) =>
      (db.update(db.customerBalanceTable)
            ..where((t) => t.customerId.equals('c-1')))
          .write(CustomerBalanceTableCompanion(currentBalance: drift.Value(balance)));

  Future<void> pay({
    String id = 'pay-1',
    int amount = 500,
    PaymentType type = PaymentType.cash,
    String? visitId,
  }) => payments.recordPayment(
    Payment(
      id: id,
      customerId: 'c-1',
      amount: amount,
      type: type,
      createdAt: soldAt,
      visitId: visitId,
    ),
  );

  Future<void> recordVisit() => DriftVisitRepository(db).recordVisit(
    Visit(
      visitId: 'v-1',
      routeStopId: 's-1',
      customerId: 'c-1',
      visitType: VisitType.visit,
      arrivedAt: soldAt,
    ),
  );

  List<Json> sent(String entity) => [
    for (final r in (server.pushBodies.last[entity] as List? ?? const []))
      Map<String, dynamic>.from(r as Map),
  ];

  Future<int> displayedBalance() =>
      payments.watchCustomerBalance('c-1').first;

  test('sales travel after visits and before container movements and payments', () async {
    await pay();
    await sell();
    await recordVisit();
    await DriftInventoryRepository(db).recordContainerMovement(
      ContainerMovement(
        id: 'm-1',
        customerId: 'c-1',
        containerType: 'BIDON_20L',
        deliveredQuantity: 2,
        returnedQuantity: 0,
        createdAt: soldAt,
      ),
    );

    await engine.push();

    expect(server.pushBodies.single.keys.toList(), [
      'visits',
      'sales',
      'container_movements',
      'payments',
    ]);
  });

  test(
    'a sale travels with its details and the unit prices the draft computed, linked to the visit of its stop, and stores its server id',
    () async {
      await recordVisit();
      await sell(
        items: const [
          SaleItem(product: water, quantity: 2),
          SaleItem(product: soda, quantity: 1),
        ],
        // The visit screen links a sale to the stop being visited.
        visitId: 's-1',
      );

      await engine.push();

      expect(sent('sales'), [
        {
          'uuid': 'sale-1',
          'customer_id': 10,
          'visit_uuid': 'v-1',
          'date': '2026-10-19T12:30:00.000Z',
          'total': 2800,
          'is_credit_sale': true,
          'credit_applied': 0,
          'notes': null,
          'details': [
            {
              'product_id': 21,
              'customer_agreement_id': 31,
              'quantity': 2,
              'unit_price': 1200,
              'prepaid_quantity': 0,
            },
            {
              'product_id': 22,
              'customer_agreement_id': null,
              'quantity': 1,
              'unit_price': 400,
              'prepaid_quantity': 0,
            },
          ],
        },
      ]);
      // Money travels as whole pesos.
      final sale = sent('sales').single;
      expect(sale['total'], isA<int>());
      for (final detail in sale['details'] as List) {
        expect((detail as Map)['unit_price'], isA<int>());
      }
      expect(sent('payments'), isEmpty);
      final row = await db.select(db.saleTable).getSingle();
      expect(row.serverId, isNotNull);
      expect(await queue.countPending(), 0);
    },
  );

  test(
    'a sale paid on the spot is settled by payments linked to it',
    () async {
      await sell(method: PaymentMethod.mixed, cash: 1000, transfer: 1400);

      await engine.push();

      expect(sent('sales').single['is_credit_sale'], false);
      final settled = sent('payments');
      expect(settled.map((p) => p['sale_uuid']), ['sale-1', 'sale-1']);
      expect(settled.map((p) => p['payment_method_id']), [5, 6]);
      expect(settled.map((p) => p['amount']), [1000, 1400]);
      expect(settled.map((p) => p['amount']), everyElement(isA<int>()));
      expect(await displayedBalance(), 1000);
    },
  );

  test(
    'S5: a partial sale travels with its whole total, is_credit_sale true '
    '(S1 of rental-and-credit-balance) and credit_applied 0; its payments '
    'carry what was collected',
    () async {
      await sell(id: 'sale-cash', method: PaymentMethod.cash, cash: 2000);
      await sell(
        id: 'sale-mixed',
        method: PaymentMethod.mixed,
        cash: 1000,
        transfer: 1000,
      );

      await engine.push();

      final sales = sent('sales');
      expect(sales.map((s) => (s['uuid'], s['total'], s['is_credit_sale'])), [
        ('sale-cash', 2400.0, true),
        ('sale-mixed', 2400.0, true),
      ]);
      for (final s in sales) {
        expect(s['credit_applied'], 0);
        expect(s.keys.toSet(), {
          'uuid',
          'customer_id',
          'date',
          'total',
          'is_credit_sale',
          'credit_applied',
          'notes',
          'details',
        });
      }
      final settled = sent('payments');
      expect(
        settled.map(
          (p) => (p['sale_uuid'], p['payment_method_id'], p['amount']),
        ),
        [
          ('sale-cash', 5, 2000.0),
          ('sale-mixed', 5, 1000.0),
          ('sale-mixed', 6, 1000.0),
        ],
      );
      // 1000 owed before, plus 400 and 400 left unpaid.
      expect(await displayedBalance(), 1800);
    },
  );

  group('S1/S2 (rental-and-credit-balance): credit_applied and '
      'is_credit_sale = linked collected + credit applied < total', () {
    Future<Json> pushedSale() async {
      await engine.push();
      return sent('sales').single;
    }

    test('fiado without credit: true, credit_applied 0', () async {
      await sell(method: PaymentMethod.credit);

      final sale = await pushedSale();
      expect((sale['is_credit_sale'], sale['credit_applied']), (true, 0));
      expect(sale['credit_applied'], isA<int>());
    });

    test('paid in full: false', () async {
      await sell(method: PaymentMethod.cash);

      final sale = await pushedSale();
      expect((sale['is_credit_sale'], sale['credit_applied']), (false, 0));
    });

    test('S9: 500 applied and the rest collected: false, credit_applied '
        '500, one payment of the rest', () async {
      await startAt(-500);
      await sell(method: PaymentMethod.cash, creditApplied: 500);

      final sale = await pushedSale();
      expect((sale['total'], sale['is_credit_sale']), (2400, false));
      expect(sale['credit_applied'], 500);
      expect(sent('payments').map((p) => (p['sale_uuid'], p['amount'])), [
        ('sale-1', 1900.0),
      ]);
      expect(await displayedBalance(), 0);
    });

    test('credit covering the whole total: false, no payments', () async {
      await startAt(-5000);
      await sell(method: PaymentMethod.cash, creditApplied: 2400);

      final sale = await pushedSale();
      expect((sale['is_credit_sale'], sale['credit_applied']), (false, 2400));
      expect(sent('payments'), isEmpty);
      expect(await displayedBalance(), -2600);
    });

    test('partial cash: true', () async {
      await sell(method: PaymentMethod.cash, cash: 2000);

      final sale = await pushedSale();
      expect(sale['is_credit_sale'], true);
    });

    test('fiado with some credit applied: true', () async {
      await startAt(-500);
      await sell(method: PaymentMethod.credit, creditApplied: 500);

      final sale = await pushedSale();
      expect((sale['is_credit_sale'], sale['credit_applied']), (true, 500));
    });
  });

  test(
    'S9: a sale paid together with the previous debt pushes both payments '
    'with one transaction uuid; payments outside it carry none',
    () async {
      await sell(method: PaymentMethod.transfer, debtAmount: 1000);
      await pay(id: 'pay-alone', amount: 300);

      await engine.push();

      final sentPayments = sent('payments');
      final operation = [
        for (final p in sentPayments)
          if (p['uuid'] != 'pay-alone') p,
      ];
      expect(
        operation.map((p) => (p['sale_uuid'], p['amount'])),
        [('sale-1', 2400.0), (null, 1000.0)],
      );
      expect(operation.map((p) => p['payment_method_id']), [6, 6]);
      final uuids = {for (final p in operation) p['transaction_uuid']};
      expect(uuids.single, isA<String>());
      final alone = sentPayments.singleWhere((p) => p['uuid'] == 'pay-alone');
      expect(alone.containsKey('transaction_uuid'), isFalse);
      expect(await displayedBalance(), -300);
    },
  );

  test(
    'a payment travels with or without a visit and stores its server id',
    () async {
      await recordVisit();
      // From the customer profile: no visit, no sale.
      await pay(id: 'pay-1', amount: 500);
      // From the visit screen, linked to the stop being visited.
      await pay(
        id: 'pay-2',
        amount: 250,
        type: PaymentType.transfer,
        visitId: 's-1',
      );

      await engine.push();

      expect(sent('payments'), [
        {
          'uuid': 'pay-1',
          'customer_id': 10,
          'payment_method_id': 5,
          'amount': 500.0,
          'paid_at': '2026-10-19T12:30:00.000Z',
        },
        {
          'uuid': 'pay-2',
          'customer_id': 10,
          'visit_uuid': 'v-1',
          'payment_method_id': 6,
          'amount': 250.0,
          'paid_at': '2026-10-19T12:30:00.000Z',
        },
      ]);
      final rows = await db.select(db.paymentTable).get();
      expect(rows.map((r) => r.serverId), everyElement(isNotNull));
      expect(await queue.countPending(), 0);
    },
  );

  test(
    'a sale of a product the server does not know is rejected on the device',
    () async {
      await db.into(db.productTable).insert(
            ProductTableCompanion.insert(
              productId: const drift.Value('p-local'),
              name: 'Local',
              price: 10,
            ),
          );
      await sell(
        items: const [
          SaleItem(
            product: Product(id: 'p-local', name: 'Local', unitLabel: '', price: 10),
            quantity: 1,
          ),
        ],
      );

      await engine.push();

      expect(server.pushBodies, isEmpty);
      final rejected = await queue.getRejected();
      expect(rejected.single.entityId, 'sale-1');
      expect(await displayedBalance(), 1000);
    },
  );

  test(
    'the balance shown in the profile and on the stop includes pending sales and payments',
    () async {
      await sell(); // credit 2400
      await pay(amount: 500);

      expect(await displayedBalance(), 2900);
      final stop = (await DriftRouteRepository(db).watchDayStops().first).single;
      expect(stop.customer.debtAmount, 2900);
    },
  );

  test(
    'a download replaces the balance with the server one plus what is still pending',
    () async {
      await db.into(db.syncStateTable).insert(
            SyncStateTableCompanion.insert(
              key: SyncService.pullCursorKey,
              value: '2026-10-19T12:00:00+00:00',
            ),
          );
      await sell(); // credit 2400, accepted by this push
      await engine.push();
      await pay(amount: 500); // still pending
      server.pullRows = {
        'customer_balances': [
          {'id': 500, 'customer_id': 10, 'current_balance': '3300.00', 'enabled': true},
        ],
      };

      await sync.pull();

      expect(await displayedBalance(), 2800);
      final stop = (await DriftRouteRepository(db).watchDayStops().first).single;
      expect(stop.customer.debtAmount, 2800);
    },
  );

  test(
    'a sale or payment the server rejects no longer counts in the balance',
    () async {
      await sell(); // credit 2400
      await pay(amount: 300);
      server.answer = (entity, r) => _rejected(r);

      await engine.push();

      expect((await queue.getRejected()).length, 2);
      expect(await displayedBalance(), 1000);
    },
  );

  group('records made during an open visit', () {
    Future<void> returnContainers({String? visitId}) =>
        DriftInventoryRepository(db).recordContainerMovement(
          ContainerMovement(
            id: 'm-1',
            customerId: 'c-1',
            containerType: 'BIDON_20L',
            deliveredQuantity: 0,
            returnedQuantity: 2,
            createdAt: soldAt,
            visitId: visitId,
          ),
        );

    test('wait in the outbox while the visit of their stop is open', () async {
      await sell(method: PaymentMethod.cash, visitId: 's-1');
      await pay(id: 'pay-debt', visitId: 's-1');
      await returnContainers(visitId: 's-1');
      final pendingBefore = await queue.countPending();

      await engine.push();

      final bodies = server.pushBodies;
      for (final body in bodies) {
        expect(body.containsKey('sales'), isFalse);
        expect(body.containsKey('payments'), isFalse);
        expect(body.containsKey('container_movements'), isFalse);
      }
      expect(await queue.countPending(), pendingBefore);
      expect(await queue.getRejected(), isEmpty);
    });

    test('travel with the visit once it is closed', () async {
      await sell(method: PaymentMethod.cash, visitId: 's-1');
      await pay(id: 'pay-debt', visitId: 's-1');
      await returnContainers(visitId: 's-1');
      await engine.push();

      await recordVisit();
      await engine.push();

      expect(sent('sales').single['visit_uuid'], 'v-1');
      expect(sent('payments'), hasLength(2));
      for (final p in sent('payments')) {
        expect(p['visit_uuid'], 'v-1');
      }
      expect(sent('container_movements').single['visit_uuid'], 'v-1');
      expect(await queue.countPending(), 0);
    });

    test('the status counts them as held by their stop until it closes', () async {
      await sell(visitId: 's-1');
      await pay(id: 'pay-debt', visitId: 's-1');
      await returnContainers(visitId: 's-1');
      final linked = await queue.countPending();
      await pay(id: 'pay-profile');

      final status = await engine.status();
      expect(status.heldCount, linked);
      expect(status.heldStopIds, {'s-1'});
      expect(status.pendingCount, linked + 1);

      final held = engine.watchStatus().map((s) => s.heldCount);
      final closed = expectLater(held, emitsThrough(0));
      await recordVisit();
      await closed;
      expect((await engine.status()).heldStopIds, isEmpty);
    });

    test('a payment without a visit is not held by an open stop', () async {
      await sell(method: PaymentMethod.cash, visitId: 's-1');
      await pay(id: 'pay-profile');

      await engine.push();

      expect(sent('payments').single['uuid'], 'pay-profile');
      expect(sent('sales'), isEmpty);
    });

    test('a stop of a past day does not hold them', () async {
      await db.into(db.routeTable).insert(
            RouteTableCompanion.insert(
              routeId: const drift.Value('r-old'),
              route_date: '2020-01-01',
              serverId: const drift.Value(6),
            ),
          );
      await db.into(db.routeStopTable).insert(
            RouteStopTableCompanion.insert(
              routeStopId: const drift.Value('s-old'),
              routeId: 'r-old',
              customerId: 'c-1',
              sequence: 1,
              scheduledAt: DateTime(2020),
              serverId: const drift.Value(60),
            ),
          );
      await pay(id: 'pay-old', visitId: 's-old');

      await engine.push();

      expect(sent('payments').single['uuid'], 'pay-old');
      expect(sent('payments').single.containsKey('visit_uuid'), isFalse);
    });

    /// Every `visit_uuid` a request carries names a visit of that same
    /// request: the server resolves it only within the request (S1).
    void expectVisitsTravelWithTheirRecords() {
      for (final body in server.pushBodies) {
        final visits = {
          for (final v in (body['visits'] as List? ?? const []))
            (v as Map)['uuid'],
        };
        for (final entity in ['sales', 'payments', 'container_movements']) {
          for (final r in (body[entity] as List? ?? const [])) {
            final visit = (r as Map)['visit_uuid'];
            if (visit != null) {
              expect(visits, contains(visit), reason: '$entity ${r['uuid']}');
            }
          }
        }
      }
    }

    test('S1: a visit closed while a push is being planned does not let its '
        'records outrun it', () async {
      await sell(method: PaymentMethod.cash, visitId: 's-1');
      await pay(id: 'pay-debt', visitId: 's-1');
      await returnContainers(visitId: 's-1');

      // The driver closes the visit while the cycle reads the queue.
      final pushing = engine.push();
      final closing = recordVisit();
      await Future.wait([pushing, closing]);
      await engine.push();

      expectVisitsTravelWithTheirRecords();
      expect(sent('sales').single['visit_uuid'], 'v-1');
      expect(sent('payments'), hasLength(2));
      expect(sent('container_movements'), hasLength(1));
      expect(await queue.getRejected(), isEmpty);
      expect(await queue.countPending(), 0);
    });

    test('S2: a push that starts while the driver closes the visit sees the '
        'visit and its queued change together', () async {
      await sell(method: PaymentMethod.cash, visitId: 's-1');
      await pay(id: 'pay-debt', visitId: 's-1');
      await returnContainers(visitId: 's-1');
      final completeVisit = CompleteVisitUseCase(
        routeRepo: DriftRouteRepository(db),
        visitRepo: DriftVisitRepository(db),
        transaction: driftTransactionRunner(db),
      );

      // The visit is being closed (its unit of work) when the cycle starts.
      final closing = completeVisit.execute(
        stopId: 's-1',
        customerId: 'c-1',
        visitType: VisitType.sale,
        nextStatus: StopStatus.done,
      );
      final pushing = engine.push();
      await Future.wait([closing, pushing]);
      await engine.push();

      expectVisitsTravelWithTheirRecords();
      expect(sent('sales').single['visit_uuid'], sent('visits').single['uuid']);
      expect(sent('payments'), hasLength(2));
      expect(sent('container_movements'), hasLength(1));
      expect(await queue.getRejected(), isEmpty);
      expect(await queue.countPending(), 0);
    });
  });
}
