import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/data/repositories/rental_prepayment.repository.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/rentals/domain/usecases/cancel_rental_prepayment.usecase.dart';
import 'package:app/features/rentals/domain/usecases/register_rental_prepayment.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/pull/pull_applier.dart' show dateOnly;
import 'package:app/features/sync/push/customer_rental_quantity_change_pusher.dart';
import 'package:app/features/sync/push/customer_rental_start_pusher.dart';
import 'package:app/features/sync/push/driver_expense_cancellation_pusher.dart';
import 'package:app/features/sync/push/payment_cancellation_pusher.dart';
import 'package:app/features/sync/push/rental_prepayment_cancellation_pusher.dart';
import 'package:app/features/sync/push/rental_prepayment_pusher.dart';
import 'package:app/features/sync/push/sale_cancellation_pusher.dart'
    show cancellationUuid;
import 'package:app/features/sync/push/sale_pusher.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';

import '../../support/fake_http_adapter.dart';

typedef Json = Map<String, dynamic>;

/// S6 (#7): `rental_prepayments` pushed after the rental starts and
/// quantity changes and `rental_prepayment_cancellations` after the
/// cancellations, only with the flag on; the bootstrap and the pull bring
/// the rental's prepaid periods, paid until, next due and its prepayments
/// back, tolerating their absence.
void main() {
  late AppDatabase db;
  late DriftRentalPrepaymentRepository repo;
  late DriftPendingChangeRepository queue;
  final now = DateTime.now();
  final recordedAt = DateTime(now.year, now.month, now.day, 9, 15);
  final today = dateOnly(now);
  var ids = 0;

  Future<void> seedRental(String id, {int? serverId}) => db
      .into(db.customerRentalTable)
      .insert(
        CustomerRentalTableCompanion.insert(
          rentalId: Value(id),
          customerId: 'c-1',
          productId: 'rental',
          startedOn: const Value('2026-11-15'),
          nextChargeOn: const Value('2026-12-15'),
          chargeDay: const Value(15),
          fee: const Value(43000),
          serverId: Value(serverId),
        ),
      );

  setUp(() async {
    ids = 0;
    db = AppDatabase(NativeDatabase.memory());
    repo = DriftRentalPrepaymentRepository(db);
    queue = DriftPendingChangeRepository(db);
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const Value('c-1'),
            name: 'Ana',
            serverId: const Value(11),
          ),
        );
    await db
        .into(db.productTable)
        .insert(
          ProductTableCompanion.insert(
            productId: const Value('rental'),
            name: 'Dispenser',
            price: 43000,
            serverId: const Value(3),
          ),
        );
    await seedRental('r-1', serverId: 80);
  });
  tearDown(() => db.close());

  Future<RentalPrepayment> prepay(
    int periods, {
    String rentalId = 'r-1',
    RentalPrepaymentMethod method = RentalPrepaymentMethod.cash,
    DateTime? transferDate,
    String? visitId,
  }) =>
      RegisterRentalPrepaymentUseCase(
        repo: repo,
        rentals: DriftRentalRepository(db),
        transaction: driftTransactionRunner(db),
        enabled: true,
        now: () => recordedAt,
        newId: () => 'pre-${++ids}',
      ).execute(
        rentalId: rentalId,
        periods: periods,
        method: method,
        transferDate: transferDate,
        visitId: visitId,
      );

  group('push', () {
    final pushed = <Json>[];
    late Json Function(String entity, Json record) answer;

    Dio dio() =>
        Dio(BaseOptions(baseUrl: 'https://api.example.test'))
          ..httpClientAdapter = FakeHttpAdapter((options) {
            final body = Map<String, dynamic>.from(options.data as Map);
            pushed.add(body);
            return FakeHttpAdapter.json(200, {
              'data': {
                for (final MapEntry(:key, :value) in body.entries)
                  key: [
                    for (final r in value as List)
                      answer(key, Map<String, dynamic>.from(r as Map)),
                  ],
              },
              'message': null,
            });
          });

    SyncEngine engine({required bool rentalPrepayments}) {
      final client = dio();
      return SyncEngine(
        dio: client,
        db: db,
        sync: SyncService(client, db),
        now: () => recordedAt,
        rentalDeliveries: true,
        rentalPrepayments: rentalPrepayments,
      );
    }

    setUp(() {
      pushed.clear();
      var serverIds = 500;
      answer = (_, r) => {
        'uuid': r['uuid'],
        'status': 'accepted',
        'server_id': ++serverIds,
      };
    });

    test('with the flag on a prepayment travels as rental_prepayments and '
        'learns its server id', () async {
      await prepay(2);
      await prepay(
        1,
        method: RentalPrepaymentMethod.transfer,
        transferDate: DateTime(
          recordedAt.year,
          recordedAt.month,
          recordedAt.day,
        ),
      );

      await engine(rentalPrepayments: true).push();

      expect(pushed, hasLength(1));
      expect(pushed.single['rental_prepayments'], [
        {
          'uuid': 'pre-1',
          'customer_rental_id': 80,
          'periods': 2,
          'amount': 86000,
          'payment_method': 'CASH',
          'recorded_at': recordedAt.toUtc().toIso8601String(),
        },
        {
          'uuid': 'pre-2',
          'customer_rental_id': 80,
          'periods': 1,
          'amount': 43000,
          'payment_method': 'TRANSFER',
          'transfer_date': today,
          'recorded_at': recordedAt.toUtc().toIso8601String(),
        },
      ]);
      expect(await queue.getPending(), isEmpty);
      final rows = await (db.select(
        db.rentalPrepaymentTable,
      )..orderBy([(t) => OrderingTerm.asc(t.prepaymentId)])).get();
      expect(rows.map((r) => r.serverId), [501, 502]);
      expect(
        (await repo.watchForRental('r-1').first).every((p) => p.pushed),
        isTrue,
      );
    });

    test('a rental the server does not know yet goes by its uuid, and the '
        'visit by its uuid', () async {
      await seedRental('r-new');
      await db
          .into(db.routeTable)
          .insert(
            RouteTableCompanion.insert(
              routeId: const Value('route-1'),
              route_date: today,
            ),
          );
      await db
          .into(db.routeStopTable)
          .insert(
            RouteStopTableCompanion.insert(
              routeStopId: const Value('stop-1'),
              routeId: 'route-1',
              customerId: 'c-1',
              sequence: 1,
              scheduledAt: recordedAt,
              status: const Value('visited'),
            ),
          );
      await db
          .into(db.visitTable)
          .insert(
            VisitTableCompanion.insert(
              visitId: const Value('visit-1'),
              routeStopId: 'stop-1',
              customerId: 'c-1',
              visitType: 'delivery',
              arrived_at: recordedAt,
              serverId: const Value(77),
            ),
          );
      await prepay(1, rentalId: 'r-new', visitId: 'stop-1');

      await engine(rentalPrepayments: true).push();

      expect(pushed.single['rental_prepayments'], [
        {
          'uuid': 'pre-1',
          'customer_rental_uuid': 'r-new',
          'periods': 1,
          'amount': 43000,
          'payment_method': 'CASH',
          'visit_uuid': 'visit-1',
          'recorded_at': recordedAt.toUtc().toIso8601String(),
        },
      ]);
    });

    test('one made in a visit still open waits in the outbox', () async {
      await db
          .into(db.routeTable)
          .insert(
            RouteTableCompanion.insert(
              routeId: const Value('route-1'),
              route_date: today,
            ),
          );
      await db
          .into(db.routeStopTable)
          .insert(
            RouteStopTableCompanion.insert(
              routeStopId: const Value('stop-1'),
              routeId: 'route-1',
              customerId: 'c-1',
              sequence: 1,
              scheduledAt: recordedAt,
            ),
          );
      await prepay(1, visitId: 'stop-1');

      await engine(rentalPrepayments: true).push();

      expect(pushed, isEmpty);
      expect(
        (await queue.getPending()).single.entity,
        PendingEntity.rentalPrepayment,
      );
    });

    test('a cancellation travels as rental_prepayment_cancellations', () async {
      await prepay(2);
      await engine(rentalPrepayments: true).push();
      await CancelRentalPrepaymentUseCase(
        repo: repo,
        transaction: driftTransactionRunner(db),
        now: () => recordedAt.add(const Duration(hours: 2)),
      ).execute('pre-1', reason: 'Se equivocó de monto');
      final changeId = (await queue.getPending()).single.id;

      await engine(rentalPrepayments: true).push();

      final uuid = cancellationUuid('rental_prepayment', 'pre-1', changeId);
      expect(pushed.last, {
        'rental_prepayment_cancellations': [
          {
            'uuid': uuid,
            'rental_prepayment_uuid': 'pre-1',
            'cancelled_at': recordedAt
                .add(const Duration(hours: 2))
                .toUtc()
                .toIso8601String(),
            'reason': 'Se equivocó de monto',
          },
        ],
      });
      expect(await queue.getPending(), isEmpty);
    });

    test(
      'a rejected cancellation is taken back and keeps its reason',
      () async {
        await prepay(2);
        await engine(rentalPrepayments: true).push();
        await CancelRentalPrepaymentUseCase(
          repo: repo,
          transaction: driftTransactionRunner(db),
          now: () => recordedAt,
        ).execute('pre-1', reason: 'Error');
        answer = (_, r) => {
          'uuid': r['uuid'],
          'status': 'rejected',
          'error':
              'No se puede anular: ya se usó al menos una cuota adelantada.',
        };

        await engine(rentalPrepayments: true).push();

        final kept = (await repo.watchForRental('r-1').first).single;
        expect(kept.status, RentalPrepaymentStatus.active);
        expect(kept.cancelledAt, isNull);
        expect(
          (await queue.getRejected()).single.rejectionReason,
          'No se puede anular: ya se usó al menos una cuota adelantada.',
        );
      },
    );

    test(
      'a rejected prepayment leaves the device and keeps its reason',
      () async {
        await prepay(2);
        answer = (_, r) => {
          'uuid': r['uuid'],
          'status': 'rejected',
          'error': r'El monto no coincide con 2 cuotas de $45.000.',
        };

        await engine(rentalPrepayments: true).push();

        expect(await repo.watchForRental('r-1').first, isEmpty);
        final rejected = (await queue.getRejected()).single;
        expect(rejected.entity, PendingEntity.rentalPrepayment);
        expect(
          rejected.rejectionReason,
          r'El monto no coincide con 2 cuotas de $45.000.',
        );
      },
    );

    test('with the flag off nothing about prepayments is pushed', () async {
      // Queued while the flag was on in another build.
      await prepay(1);

      await engine(rentalPrepayments: false).push();

      expect(pushed, isEmpty);
      expect(
        (await queue.getPending()).single.entity,
        PendingEntity.rentalPrepayment,
      );
    });

    test('the prepayment pushers go after the rental starts and quantity '
        'changes and after the cancellations, only with the flag on; off, '
        'the pushers are the same as before', () {
      final on = SyncEngine.defaultPushers(
        db,
        rentalDeliveries: true,
        driverExpenses: true,
        rentalPrepayments: true,
      );
      final off = SyncEngine.defaultPushers(
        db,
        rentalDeliveries: true,
        driverExpenses: true,
      );

      int at<T>(List<Object> pushers) => pushers.indexWhere((p) => p is T);
      expect(
        at<RentalPrepaymentPusher>(on),
        greaterThan(at<CustomerRentalStartPusher>(on)),
      );
      expect(
        at<RentalPrepaymentPusher>(on),
        at<CustomerRentalQuantityChangePusher>(on) + 1,
      );
      expect(at<RentalPrepaymentPusher>(on), lessThan(at<SalePusher>(on)));
      expect(
        at<RentalPrepaymentCancellationPusher>(on),
        greaterThan(at<PaymentCancellationPusher>(on)),
      );
      expect(
        at<RentalPrepaymentCancellationPusher>(on),
        at<DriverExpenseCancellationPusher>(on) + 1,
      );
      expect(
        on.whereType<RentalPrepaymentPusher>().single.wireKey,
        'rental_prepayments',
      );
      expect(
        on.whereType<RentalPrepaymentCancellationPusher>().single.wireKey,
        'rental_prepayment_cancellations',
      );
      expect(off.whereType<RentalPrepaymentPusher>(), isEmpty);
      expect(off.whereType<RentalPrepaymentCancellationPusher>(), isEmpty);
      expect(
        [
          for (final p in on)
            if (p is! RentalPrepaymentPusher &&
                p is! RentalPrepaymentCancellationPusher)
              p.runtimeType,
        ],
        [for (final p in off) p.runtimeType],
      );
    });
  });

  group('download', () {
    late Json bootstrap;
    late Json pull;

    Json prepaymentRow(
      int id,
      String? uuid, {
      int rental = 80,
      int periods = 2,
      Object amount = '86000.00',
      String method = 'CASH',
      String? transferDate,
      String status = 'active',
      int consumed = 0,
    }) => {
      'id': id,
      'uuid': uuid,
      'customer_rental_id': rental,
      'periods': periods,
      'period_fee': '43000.00',
      'amount': amount,
      'payment_method': method,
      'transfer_date': transferDate,
      'recorded_at': '${today}T12:00:00.000000Z',
      'status': status,
      'consumed_periods': consumed,
    };

    Json rentalRow({Map<String, Object?> extra = const {}}) => {
      'id': 80,
      'customer_id': 11,
      'product_id': 3,
      'started_on': '2026-11-15',
      'next_charge_on': '2026-12-15',
      'enabled': true,
      'fee': '43000.00',
      'charge_day': 15,
      ...extra,
    };

    Json day({List<Json>? rentals, List<Json>? prepayments}) => {
      'data': {
        'products': [
          {
            'id': 3,
            'name': 'Dispenser',
            'price': '43000.00',
            'is_rental': true,
          },
        ],
        'customers': [
          {'id': 11, 'name': 'Ana', 'rentals': ?rentals},
        ],
        'container_types': const [],
        'payment_methods': const [],
        'visits': const [],
        'sales': const [],
        'payments': const [],
        'container_movements': const [],
        'rental_prepayments': ?prepayments,
        'server_time': '${today}T12:30:00+00:00',
      },
      'message': null,
    };

    Json page(Map<String, List<Json>> rows) => {
      'data': rows,
      'meta': {
        'page': 1,
        'per_page': 200,
        'is_last_page': true,
        'until': '${today}T13:00:00+00:00',
        'cursor': '${today}T12:59:55+00:00',
      },
      'message': null,
    };

    SyncService service({bool rentalPrepayments = true}) => SyncService(
      Dio(BaseOptions(baseUrl: 'https://api.example.test'))
        ..httpClientAdapter = FakeHttpAdapter(
          (options) => FakeHttpAdapter.json(
            200,
            options.path == '/sync/bootstrap' ? bootstrap : pull,
          ),
        ),
      db,
      today: () => now,
      rentalPrepayments: rentalPrepayments,
    );

    Future<CustomerRental> rental() async => (await DriftRentalRepository(
      db,
    ).watchActiveRentals('c-1').first).single;

    Future<Map<String, RentalPrepayment>> stored() async => {
      for (final p in await repo.watchForRental('r-1').first) p.id: p,
    };

    Future<void> withCursor() => db
        .into(db.syncStateTable)
        .insert(
          SyncStateTableCompanion.insert(
            key: SyncService.pullCursorKey,
            value: '${today}T00:00:00+00:00',
          ),
        );

    test('the bootstrap stores the rental\'s prepaid periods, paid until, '
        'next due and its prepayments', () async {
      final own = await prepay(2);
      await queue.markSent([for (final c in await queue.getPending()) c.id]);
      bootstrap = day(
        rentals: [
          rentalRow(
            extra: {
              'prepaid_periods': 3,
              'paid_until': '2027-03-14',
              'next_due_on': '2027-03-15',
            },
          ),
        ],
        prepayments: [
          prepaymentRow(11, own.id),
          prepaymentRow(
            12,
            'office-uuid',
            periods: 1,
            amount: '43000.00',
            method: 'TRANSFER',
            transferDate: '2026-12-05',
            consumed: 1,
          ),
          prepaymentRow(13, null, status: 'cancelled'),
          // A rental not on the device: dropped.
          prepaymentRow(14, 'other', rental: 999),
        ],
      );

      await service().bootstrap();

      final r = await rental();
      expect(r.prepaidPeriods, 3);
      expect(r.paidUntil, '2027-03-14');
      expect(r.nextDueOn, '2027-03-15');
      final byId = await stored();
      expect(
        byId.keys,
        unorderedEquals([own.id, 'office-uuid', 'server-prepayment-13']),
      );
      expect(byId[own.id]!.pushed, isTrue);
      final office = byId['office-uuid']!;
      expect(office.periods, 1);
      expect(office.periodFee, 43000);
      expect(office.amount, 43000);
      expect(office.method, RentalPrepaymentMethod.transfer);
      expect(office.transferDate, DateTime(2026, 12, 5));
      expect(office.consumedPeriods, 1);
      expect(office.canCancel, isFalse);
      expect(office.recordedAt, DateTime.parse('${today}T12:00:00Z').toLocal());
      expect(
        byId['server-prepayment-13']!.status,
        RentalPrepaymentStatus.cancelled,
      );
      final rows = {
        for (final r in await db.select(db.rentalPrepaymentTable).get())
          r.prepaymentId: r,
      };
      expect(rows[own.id]!.serverId, 11);
      expect(rows['office-uuid']!.customerId, 'c-1');
      expect(await queue.getPending(), isEmpty);
    });

    test('the bootstrap keeps an unsent local prepayment as it is', () async {
      final own = await prepay(2);
      bootstrap = day(
        rentals: [rentalRow()],
        prepayments: [prepaymentRow(11, own.id, periods: 5, amount: 1)],
      );

      await service().bootstrap();

      final kept = (await stored())[own.id]!;
      expect(kept.periods, 2);
      expect(kept.amount, 86000);
      // The server already holds it: it learns its id.
      final row = await db.select(db.rentalPrepaymentTable).getSingle();
      expect(row.serverId, 11);
    });

    test('the bootstrap tolerates the fields absent, and the flag off '
        'ignores them', () async {
      bootstrap = day(rentals: [rentalRow()]);
      await service().bootstrap();
      var r = await rental();
      expect([r.prepaidPeriods, r.paidUntil, r.nextDueOn], [null, null, null]);
      expect(await stored(), isEmpty);

      bootstrap = day(
        rentals: [
          rentalRow(extra: {'prepaid_periods': 3, 'paid_until': '2027-03-14'}),
        ],
        prepayments: [prepaymentRow(12, 'office-uuid')],
      );
      await service(rentalPrepayments: false).bootstrap();
      r = await rental();
      expect([r.prepaidPeriods, r.paidUntil], [null, null]);
      expect(await stored(), isEmpty);
    });

    test('the pull applies the rental fields, the prepayments and the '
        'cancellations, and settles a queued cancellation', () async {
      await withCursor();
      final mine = await prepay(1);
      final other = await prepay(2);
      await queue.markSent([for (final c in await queue.getPending()) c.id]);
      await repo.linkServerId(mine.id, 21);
      await repo.linkServerId(other.id, 22);
      await CancelRentalPrepaymentUseCase(
        repo: repo,
        transaction: driftTransactionRunner(db),
        now: () => recordedAt,
      ).execute(other.id, reason: 'Me equivoqué');
      pull = page({
        'customer_rentals': [
          rentalRow(
            extra: {
              'prepaid_periods': 1,
              'paid_until': '2027-01-14',
              'next_due_on': '2027-01-15',
            },
          ),
        ],
        'rental_prepayments': [
          prepaymentRow(
            21,
            mine.id,
            periods: 1,
            amount: '43000.00',
            consumed: 1,
          ),
        ],
        'rental_prepayment_cancellations': [
          {
            'rental_prepayment_id': 22,
            'cancelled_at': '${today}T13:05:00.000000Z',
            'reason': 'Me equivoqué',
          },
          {'rental_prepayment_id': 999, 'reason': 'No está en el teléfono'},
        ],
      });

      await service().pull();

      final r = await rental();
      expect(r.prepaidPeriods, 1);
      expect(r.paidUntil, '2027-01-14');
      expect(r.nextDueOn, '2027-01-15');
      final byId = await stored();
      expect(byId[mine.id]!.consumedPeriods, 1);
      expect(byId[other.id]!.status, RentalPrepaymentStatus.cancelled);
      expect(byId[other.id]!.cancellationReason, 'Me equivoqué');
      expect(await queue.getPending(), isEmpty);
    });

    test('a pulled cancellation of an active prepayment cancels it', () async {
      await withCursor();
      final mine = await prepay(1);
      await queue.markSent([for (final c in await queue.getPending()) c.id]);
      await repo.linkServerId(mine.id, 21);
      pull = page({
        'rental_prepayment_cancellations': [
          {
            'rental_prepayment_uuid': mine.id,
            'cancelled_at': '${today}T13:00:00.000000Z',
            'reason': 'Anulado por la oficina',
          },
        ],
      });

      await service().pull();

      final p = (await stored())[mine.id]!;
      expect(p.status, RentalPrepaymentStatus.cancelled);
      expect(p.cancellationReason, 'Anulado por la oficina');
      expect(p.cancelledAt, DateTime.parse('${today}T13:00:00Z').toLocal());
    });

    test('the pull tolerates the keys absent', () async {
      await withCursor();
      pull = page({});

      await service().pull();

      expect(await stored(), isEmpty);
    });
  });

  test('the queue entity names are stable', () {
    expect(PendingEntity.rentalPrepayment.wireName, 'rental_prepayment');
    expect(
      PendingEntity.rentalPrepaymentCancellation.wireName,
      'rental_prepayment_cancellation',
    );
  });
}
