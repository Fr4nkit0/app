import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';

import '../../support/fake_http_adapter.dart';

typedef Json = Map<String, dynamic>;

const _missingVisit = 'La visita referida no existe.';

/// Accepts every pushed payment unless [answer] says otherwise.
class _FakeServer {
  final List<Json> pushBodies = [];
  Json? Function(Json record)? answer;
  int _nextId = 900;

  Future<ResponseBody> handle(RequestOptions options) async {
    if (options.path != '/sync/push') {
      throw StateError('Unexpected request ${options.path}');
    }
    final body = Map<String, dynamic>.from(options.data as Map);
    pushBodies.add(body);
    return FakeHttpAdapter.json(200, {
      'data': {
        'payments': [
          for (final r in (body['payments'] as List? ?? const []))
            answer?.call(Map<String, dynamic>.from(r as Map)) ??
                {
                  'uuid': (r as Map)['uuid'],
                  'status': 'accepted',
                  'server_id': ++_nextId,
                  'review_reasons': const [],
                },
        ],
      },
      'message': null,
    });
  }
}

Json _rejected(Json record, {String error = _missingVisit, String? code}) => {
  'uuid': record['uuid'],
  'status': 'rejected',
  'server_id': null,
  'review_reasons': const [],
  'error': error,
  'code': code,
};

Json _referenceNotFound(Json record) =>
    _rejected(record, code: 'reference_not_found');

void main() {
  late AppDatabase db;
  late _FakeServer server;
  late SyncEngine engine;
  late PendingChangeRepository queue;
  late DriftPaymentRepository payments;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    server = _FakeServer();
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = FakeHttpAdapter(server.handle);
    engine = SyncEngine(dio: dio, db: db, sync: SyncService(dio, db));
    queue = DriftPendingChangeRepository(db);
    payments = DriftPaymentRepository(db);

    // Customer 10 downloaded owing 1000.
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-1'),
            name: 'Kiosco Norte',
            serverId: const drift.Value(10),
          ),
        );
    await db
        .into(db.customerBalanceTable)
        .insert(
          CustomerBalanceTableCompanion.insert(
            customerId: 'c-1',
            currentBalance: const drift.Value(1000),
            serverId: const drift.Value(500),
          ),
        );
    for (final (id, code) in [(5, 'CASH'), (6, 'TRANSFER')]) {
      await db
          .into(db.paymentMethodTable)
          .insert(
            PaymentMethodTableCompanion.insert(
              id: drift.Value(id),
              code: code,
              name: code,
            ),
          );
    }
    await payments.recordPayment(
      Payment(
        id: 'pay-1',
        customerId: 'c-1',
        amount: 300,
        type: PaymentType.cash,
        createdAt: DateTime.utc(2026, 12, 7, 12),
      ),
    );
  });
  tearDown(() => db.close());

  Future<int> displayedBalance() => payments.watchCustomerBalance('c-1').first;

  List<String> sentPaymentUuids(int push) => [
    for (final r in (server.pushBodies[push]['payments'] as List? ?? const []))
      (r as Map)['uuid'] as String,
  ];

  Future<void> pushTimes(int n) async {
    for (var i = 0; i < n; i++) {
      await engine.push();
    }
  }

  group('a reference_not_found rejection (S5)', () {
    test('leaves the change pending, rolls nothing back and resends it on '
        'the next push', () async {
      expect(await displayedBalance(), 700);
      server.answer = _referenceNotFound;

      await engine.push();

      expect(await queue.getRejected(), isEmpty);
      final pending = await queue.getPending();
      expect(
        [for (final c in pending) (c.entity, c.entityId)],
        [(PendingEntity.payment, 'pay-1')],
      );
      expect(await displayedBalance(), 700);

      await engine.push();

      expect(server.pushBodies, hasLength(2));
      expect(sentPaymentUuids(1), sentPaymentUuids(0));
      expect(sentPaymentUuids(1), hasLength(1));
    });

    test('is rejected with the server error on the 5th consecutive answer, '
        'not on the 4th, and rolled back then', () async {
      server.answer = _referenceNotFound;

      await pushTimes(SyncEngine.referenceRetryCap - 1);

      expect(await queue.getRejected(), isEmpty);
      expect(await queue.countPending(), 1);
      expect(await displayedBalance(), 700);

      await engine.push();

      expect(server.pushBodies, hasLength(SyncEngine.referenceRetryCap));
      final rejected = await queue.getRejected();
      expect(
        [for (final c in rejected) (c.entityId, c.rejectionReason)],
        [('pay-1', _missingVisit)],
      );
      expect(await queue.countPending(), 0);
      expect(await displayedBalance(), 1000);
      expect((await engine.status()).rejectedCount, 1);
    });

    test('is sent and settled once the server knows the reference', () async {
      server.answer = _referenceNotFound;
      await pushTimes(2);

      server.answer = null;
      await engine.push();

      expect(server.pushBodies, hasLength(3));
      expect(await queue.countPending(), 0);
      expect(await queue.getRejected(), isEmpty);
      final payment = await (db.select(
        db.paymentTable,
      )..where((t) => t.paymentId.equals('pay-1'))).getSingle();
      expect(payment.serverId, 901);
      expect(await displayedBalance(), 700);
    });

    test('is not counted as rejected by the status below the cap', () async {
      server.answer = _referenceNotFound;

      await pushTimes(SyncEngine.referenceRetryCap - 1);

      final status = await engine.status();
      expect(status.rejectedCount, 0);
      expect(status.pendingCount, 1);
      expect((await engine.watchStatus().first).rejectedCount, 0);
    });
  });

  group('any other rejection is permanent at once, with rollback', () {
    for (final code in [null, 'invalid', 'stop_not_found']) {
      test('code $code', () async {
        server.answer = (r) =>
            _rejected(r, error: 'Pago inválido.', code: code);

        await engine.push();

        final rejected = await queue.getRejected();
        expect(
          [for (final c in rejected) (c.entityId, c.rejectionReason)],
          [('pay-1', 'Pago inválido.')],
        );
        expect(await queue.countPending(), 0);
        expect(await displayedBalance(), 1000);
        expect((await engine.status()).rejectedCount, 1);
      });
    }
  });
}
