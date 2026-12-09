import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/pull/pull_applier.dart' show dateOnly;
import 'package:app/features/sync/push/entity_pusher.dart';
import 'package:app/features/sync/push/payment_pusher.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';

import '../../support/fake_http_adapter.dart';

/// S1 (#15): payments.transfer_date "YYYY-MM-DD", pushed only on transfers
/// and only with the flag on; read back from the bootstrap.
void main() {
  late AppDatabase db;
  late DriftPaymentRepository payments;
  // Registered on 04/12 at 21:30 local time: in UTC it is already the 5th.
  final paidAt = DateTime(2026, 12, 4, 21, 30);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    payments = DriftPaymentRepository(db);
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-1'),
            name: 'Ana',
            serverId: const drift.Value(10),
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
  });
  tearDown(() => db.close());

  Future<void> pay(String id, PaymentType type, {DateTime? transferDate}) =>
      payments.recordPayment(
        Payment(
          id: id,
          customerId: 'c-1',
          amount: 500,
          type: type,
          createdAt: paidAt,
          transferDate: transferDate,
        ),
      );

  Future<Map<String, Map<String, dynamic>>> bodies(EntityPusher pusher) async {
    final plan = await pusher.plan(
      await DriftPendingChangeRepository(db).getPending(),
    );
    return {for (final r in plan.records) r.uuid: r.body};
  }

  final paidAtWire = paidAt.toUtc().toIso8601String();

  group('push', () {
    test('the default pushers leave transfer_date out', () async {
      final pusher = SyncEngine.defaultPushers(
        db,
        today: () => paidAt,
      ).whereType<PaymentPusher>().single;
      final sent = await bodies(pusher);
      expect(sent.values.where((b) => b.containsKey('transfer_date')), isEmpty);
    });

    setUp(() async {
      await pay('cash-1', PaymentType.cash);
      await pay(
        'tr-1',
        PaymentType.transfer,
        transferDate: DateTime(2026, 12, 2),
      );
      // Registered before the flag was on: the transfer was today.
      await pay('tr-2', PaymentType.transfer);
    });

    test('with the flag off every payment is exactly as before', () async {
      expect(await bodies(PaymentPusher(db, today: () => paidAt)), {
        'cash-1': {
          'uuid': 'cash-1',
          'customer_id': 10,
          'payment_method_id': 5,
          'amount': 500,
          'paid_at': paidAtWire,
        },
        'tr-1': {
          'uuid': 'tr-1',
          'customer_id': 10,
          'payment_method_id': 6,
          'amount': 500,
          'paid_at': paidAtWire,
        },
        'tr-2': {
          'uuid': 'tr-2',
          'customer_id': 10,
          'payment_method_id': 6,
          'amount': 500,
          'paid_at': paidAtWire,
        },
      });
    });

    test('with the flag on only transfers carry transfer_date, the day of '
        'the payment when none was chosen', () async {
      final sent = await bodies(
        PaymentPusher(db, today: () => paidAt, transferDate: true),
      );

      expect(sent['cash-1'], {
        'uuid': 'cash-1',
        'customer_id': 10,
        'payment_method_id': 5,
        'amount': 500,
        'paid_at': paidAtWire,
      });
      expect(sent['tr-1'], {
        'uuid': 'tr-1',
        'customer_id': 10,
        'payment_method_id': 6,
        'amount': 500,
        'paid_at': paidAtWire,
        'transfer_date': '2026-12-02',
      });
      expect(sent['tr-2']!['transfer_date'], '2026-12-04');
    });

    test('the engine pushers follow the flag', () async {
      PaymentPusher pusherOf(List<EntityPusher> pushers) =>
          pushers.whereType<PaymentPusher>().single;

      final off = await bodies(
        pusherOf(SyncEngine.defaultPushers(db, today: () => paidAt)),
      );
      final on = await bodies(
        pusherOf(
          SyncEngine.defaultPushers(
            db,
            today: () => paidAt,
            transferDate: true,
          ),
        ),
      );

      expect(off['tr-1'], isNot(contains('transfer_date')));
      expect(on['tr-1']!['transfer_date'], '2026-12-02');
    });
  });

  group('bootstrap', () {
    final now = DateTime.now();
    final today = dateOnly(now);
    late Map<String, dynamic> response;

    Map<String, dynamic> payment(
      int id,
      int methodId, {
      Object? transferDate,
      bool withKey = true,
    }) => {
      'id': id,
      'client_uuid': 'pay-uuid-$id',
      'customer_id': 12,
      'visit_id': null,
      'sale_id': null,
      'payment_method_id': methodId,
      'amount': '500.00',
      'paid_at': '${today}T13:10:00.000000Z',
      'status': 'CONFIRMED',
      'created_at': '${today}T13:10:00.000000Z',
      'updated_at': '${today}T13:10:00.000000Z',
      if (withKey) 'transfer_date': transferDate,
    };

    Map<String, dynamic> day(List<Map<String, dynamic>> payments) => {
      'data': {
        'route': {'id': 7, 'date': today, 'status': 'IN_PROGRESS'},
        'stops': [
          {'id': 72, 'route_id': 7, 'customer_id': 12, 'status': 'PENDING'},
        ],
        'customers': [
          {
            'id': 12,
            'client_uuid': 'cust-uuid-12',
            'name': 'Beto',
            'balance': {'current_balance': '0.00'},
            'container_balances': const [],
          },
        ],
        'container_types': const [],
        'payment_methods': [
          {'id': 5, 'code': 'CASH', 'name': 'Efectivo'},
          {'id': 6, 'code': 'TRANSFER', 'name': 'Transferencia'},
        ],
        'visits': const [],
        'sales': const [],
        'payments': payments,
        'container_movements': const [],
        'server_time': '${today}T12:00:00+00:00',
      },
      'message': null,
    };

    SyncService service(AppDatabase target) => SyncService(
      Dio(BaseOptions(baseUrl: 'https://api.example.test'))
        ..httpClientAdapter = FakeHttpAdapter(
          (_) => FakeHttpAdapter.json(200, response),
        ),
      target,
      today: () => now,
    );

    test('stores transfer_date of a transfer and tolerates it null or '
        'missing', () async {
      final fresh = AppDatabase(NativeDatabase.memory());
      addTearDown(fresh.close);
      response = day([
        payment(701, 6, transferDate: '2026-12-02'),
        payment(702, 6),
        payment(703, 6, withKey: false),
        payment(704, 5),
      ]);

      await service(fresh).bootstrap();

      final stored = {
        for (final p in await fresh.select(fresh.paymentTable).get())
          p.serverId: p.transferDate,
      };
      expect(stored, {
        701: DateTime(2026, 12, 2),
        702: null,
        703: null,
        704: null,
      });
    });
  });
}
