import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/balance_corrections/data/repositories/balance_correction.repository.dart';
import 'package:app/features/balance_corrections/domain/models/balance_correction.dart';
import 'package:app/features/customers/data/repositories/drift.customer.repository.dart';
import 'package:app/features/customers/domain/usecases/disable_customer.usecase.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';
import 'package:app/features/visits/data/repositories/drift_visit.repository.dart';
import 'package:app/features/visits/domain/models/visit.dart';
import 'package:app/features/visits/domain/models/visit_type.dart';

import '../../support/fake_http_adapter.dart';

typedef Json = Map<String, dynamic>;

String _today() {
  final d = DateTime.now();
  return '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

/// S8 (L9): a disable travels in a later push than the customer's unsent
/// visit records, so the server does not flag them DisabledCustomer, and it
/// keeps the modified_at of the moment it was made.
void main() {
  late AppDatabase db;
  late SyncEngine engine;
  late PendingChangeRepository queue;
  late List<Json> pushBodies;
  late Json? Function(String entity, Json record)? answer;

  final visitedAt = DateTime.utc(2026, 12, 2, 12, 30);
  final longAgo = DateTime(2020, 1, 1);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    pushBodies = [];
    answer = null;
    var nextId = 900;
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = FakeHttpAdapter((options) async {
        final body = Map<String, dynamic>.from(options.data as Map);
        pushBodies.add(body);
        return FakeHttpAdapter.json(200, {
          'data': {
            for (final MapEntry(key: entity, value: records) in body.entries)
              entity: [
                for (final r in records as List)
                  // An empty answer leaves the record unanswered.
                  ...switch (answer?.call(
                    entity,
                    Map<String, dynamic>.from(r as Map),
                  )) {
                    null => [
                      {
                        'uuid': r['uuid'],
                        'status': 'accepted',
                        'server_id': r['server_id'] ?? ++nextId,
                        'review_reason': null,
                      },
                    ],
                    final custom when custom.isEmpty => const <Json>[],
                    final custom => [custom],
                  },
              ],
          },
          'message': null,
        });
      });
    engine = SyncEngine(dio: dio, db: db, sync: SyncService(dio, db));
    queue = DriftPendingChangeRepository(db);

    // A customer the server knows, with today's stop.
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-1'),
            name: 'Kiosco Norte',
            serverId: const drift.Value(10),
            lastModifiedDate: drift.Value(longAgo),
          ),
        );
    await db
        .into(db.routeTable)
        .insert(
          RouteTableCompanion.insert(
            routeId: const drift.Value('r-1'),
            route_date: _today(),
            serverId: const drift.Value(7),
          ),
        );
    await db
        .into(db.routeStopTable)
        .insert(
          RouteStopTableCompanion.insert(
            routeStopId: const drift.Value('s-1'),
            routeId: 'r-1',
            customerId: 'c-1',
            sequence: 1,
            scheduledAt: DateTime.now(),
            serverId: const drift.Value(70),
          ),
        );
    await db
        .into(db.containerTypeTable)
        .insert(
          ContainerTypeTableCompanion.insert(
            id: const drift.Value(3),
            code: 'BIDON_20L',
          ),
        );
    await db
        .into(db.paymentMethodTable)
        .insert(
          PaymentMethodTableCompanion.insert(
            id: const drift.Value(5),
            code: 'CASH',
            name: 'CASH',
          ),
        );
  });
  tearDown(() => db.close());

  /// The visit the driver closed at stop s-1, with a payment and a returned
  /// container linked to it.
  Future<void> closeVisitWithPaymentAndReturn() async {
    await DriftVisitRepository(db).recordVisit(
      Visit(
        visitId: 'v-1',
        routeStopId: 's-1',
        customerId: 'c-1',
        visitType: VisitType.visit,
        arrivedAt: visitedAt,
      ),
    );
    await DriftPaymentRepository(db).recordPayment(
      Payment(
        id: 'pay-1',
        customerId: 'c-1',
        amount: 500,
        type: PaymentType.cash,
        createdAt: visitedAt,
        visitId: 's-1',
      ),
    );
    await DriftInventoryRepository(db).recordContainerMovement(
      ContainerMovement(
        id: 'm-1',
        customerId: 'c-1',
        containerType: 'BIDON_20L',
        deliveredQuantity: 0,
        returnedQuantity: 2,
        createdAt: visitedAt,
        visitId: 's-1',
      ),
    );
  }

  Future<void> disable() => DisableCustomerUseCase(
    customerRepository: DriftCustomerRepository(db),
    transaction: driftTransactionRunner(db),
  ).execute('c-1');

  Future<String> storedModifiedAt() async {
    final row = await (db.select(
      db.customerTable,
    )..where((t) => t.customerId.equals('c-1'))).getSingle();
    return row.lastModifiedDate.toUtc().toIso8601String();
  }

  List<Json> recordsIn(Json body, String key) => [
    for (final r in (body[key] as List? ?? const []))
      Map<String, dynamic>.from(r as Map),
  ];

  Future<List<PendingChange>> pendingCustomerChanges() async => [
    for (final c in await queue.getPending())
      if (c.entity == PendingEntity.customer) c,
  ];

  test('a disable waits for the visit, payment and returned containers of the '
      'same customer and travels in the next push with its original '
      'modified_at', () async {
    await closeVisitWithPaymentAndReturn();
    await disable();
    final disabledAt = await storedModifiedAt();

    await engine.push();

    expect(pushBodies, hasLength(2));
    final first = pushBodies.first;
    expect(first.containsKey('customers'), isFalse);
    expect(recordsIn(first, 'visits').single['uuid'], 'v-1');
    expect(recordsIn(first, 'payments').single['uuid'], 'pay-1');
    expect(recordsIn(first, 'container_movements'), hasLength(1));

    expect(pushBodies.last.keys.toList(), ['customers']);
    expect(recordsIn(pushBodies.last, 'customers').single, {
      'uuid': 'c-1',
      'server_id': 10,
      'modified_at': disabledAt,
      'enabled': false,
    });
    expect(await queue.getPending(), isEmpty);
    expect(await queue.getRejected(), isEmpty);
  });

  test(
    'a held disable is neither rejected nor sent while a visit record of the '
    'customer is unanswered, and goes once that record is accepted',
    () async {
      await closeVisitWithPaymentAndReturn();
      await disable();
      final disabledAt = await storedModifiedAt();
      // The server answers nothing for the payment this time.
      answer = (entity, r) => entity == 'payments' ? const {} : null;

      await engine.push();

      for (final body in pushBodies) {
        expect(body.containsKey('customers'), isFalse);
      }
      expect(await queue.getRejected(), isEmpty);
      expect((await pendingCustomerChanges()), hasLength(1));
      // The other records of the push were not blocked by it.
      expect([
        for (final c in await queue.getPending()) c.entity,
      ], unorderedEquals([PendingEntity.customer, PendingEntity.payment]));

      answer = null;
      pushBodies.clear();
      await engine.push();

      expect(recordsIn(pushBodies.first, 'payments').single['uuid'], 'pay-1');
      expect(pushBodies.first.containsKey('customers'), isFalse);
      expect(
        recordsIn(pushBodies.last, 'customers').single['modified_at'],
        disabledAt,
      );
      expect(await queue.getPending(), isEmpty);
    },
  );

  test('a disable with nothing else pending for the customer travels in the '
      'same single push as before', () async {
    await disable();
    final disabledAt = await storedModifiedAt();

    await engine.push();

    expect(pushBodies, hasLength(1));
    expect(recordsIn(pushBodies.single, 'customers').single, {
      'uuid': 'c-1',
      'server_id': 10,
      'modified_at': disabledAt,
      'enabled': false,
    });
    expect(await queue.getPending(), isEmpty);
  });

  test('a disable waits for a pending balance correction of the same '
      'customer and travels in the next push', () async {
    await DriftBalanceCorrectionRepository(db).record(
      BalanceCorrection(
        id: 'bc-1',
        customerId: 'c-1',
        target: BalanceTarget.debt,
        counted: 0,
        seenBalance: 500,
        reason: 'Pago no registrado',
        correctedAt: visitedAt,
      ),
    );
    await disable();
    final disabledAt = await storedModifiedAt();

    await engine.push();

    expect(pushBodies, hasLength(2));
    final first = pushBodies.first;
    expect(first.containsKey('customers'), isFalse);
    expect(recordsIn(first, 'balance_corrections').single['uuid'], 'bc-1');
    expect(pushBodies.last.keys.toList(), ['customers']);
    expect(recordsIn(pushBodies.last, 'customers').single, {
      'uuid': 'c-1',
      'server_id': 10,
      'modified_at': disabledAt,
      'enabled': false,
    });
    expect(await queue.getPending(), isEmpty);
    expect(await queue.getRejected(), isEmpty);
  });

  test('a disable is not held by visit records of another customer', () async {
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-2'),
            name: 'Almacen Sur',
            serverId: const drift.Value(11),
          ),
        );
    await DriftPaymentRepository(db).recordPayment(
      Payment(
        id: 'pay-2',
        customerId: 'c-2',
        amount: 300,
        type: PaymentType.cash,
        createdAt: visitedAt,
      ),
    );
    await disable();

    await engine.push();

    expect(pushBodies, hasLength(1));
    expect(recordsIn(pushBodies.single, 'customers').single['uuid'], 'c-1');
    expect(recordsIn(pushBodies.single, 'payments').single['uuid'], 'pay-2');
  });

  test('a customer edit that does not disable still travels with the '
      "customer's pending visit records (unchanged)", () async {
    await closeVisitWithPaymentAndReturn();
    await (db.update(
      db.customerTable,
    )..where((t) => t.customerId.equals('c-1'))).write(
      CustomerTableCompanion(
        name: const drift.Value('Kiosco Norte II'),
        lastModifiedDate: drift.Value(DateTime.now()),
      ),
    );
    await queue.enqueue(
      entity: PendingEntity.customer,
      entityId: 'c-1',
      action: PendingAction.update,
      payload: {
        PendingChange.changedFieldsKey: const ['name'],
      },
    );

    await engine.push();

    expect(pushBodies, hasLength(1));
    final body = pushBodies.single;
    expect(recordsIn(body, 'customers').single['name'], 'Kiosco Norte II');
    expect(recordsIn(body, 'visits').single['uuid'], 'v-1');
    expect(recordsIn(body, 'payments').single['uuid'], 'pay-1');
    expect(recordsIn(body, 'container_movements'), hasLength(1));
  });

  test('a reference_not_found payment held with a deferred disable counts '
      'one retry per push, not per request (S5)', () async {
    await closeVisitWithPaymentAndReturn();
    await disable();
    answer = (entity, r) => entity == 'payments'
        ? {
            'uuid': r['uuid'],
            'status': 'rejected',
            'server_id': null,
            'review_reasons': const [],
            'error': 'La visita referida no existe.',
            'code': 'reference_not_found',
          }
        : null;
    for (var i = 0; i < SyncEngine.referenceRetryCap - 1; i++) {
      await engine.push();
    }
    expect(await queue.getRejected(), isEmpty);
    expect(
      (await queue.getPending()).where(
        (c) => c.entity == PendingEntity.payment,
      ),
      hasLength(1),
    );
  });
}
