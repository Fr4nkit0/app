import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/history/data/remote/customer_history_remote.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/history/data/repositories/customer_history_cache.dart';
import 'package:app/features/history/data/repositories/day_activity.repository.dart';
import 'package:app/features/history/data/repositories/day_cash.repository.dart';
import 'package:app/features/history/domain/customer_history_failure.dart';
import 'package:app/features/history/domain/models/customer_history_progress.dart';
import 'package:app/features/history/domain/usecases/download_customer_history.usecase.dart';

import 'customer_history_fixture.dart';
import 'fake_customer_history_remote.dart';

/// S3: the downloaded history is stored apart, page by page, with how far
/// it went, and never reaches the day's cash, balances, stock nor the push
/// queue.
void main() {
  late AppDatabase db;
  late FakeCustomerHistoryRemote remote;
  late DateTime now;
  late DownloadCustomerHistoryUseCase sync;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await seedHistoryCatalogs(db);
    remote = FakeCustomerHistoryRemote();
    now = DateTime(2026, 12, 9, 10);
    sync = DownloadCustomerHistoryUseCase(
      remote: remote,
      cache: CustomerHistoryCache(db),
      transaction: driftTransactionRunner(db),
      clock: () => now,
    );
  });
  tearDown(() => db.close());

  Future<List<(String, int, String?, String)>> stored() async => [
    for (final r in await db.select(db.customerHistoryRecordTable).get())
      (r.kind, r.serverId, r.clientUuid, r.customerId),
  ];

  group('storage and paging state', () {
    test('the first download stores every record of the page for the '
        'customer, with its cursor', () async {
      remote.answer(historyPageFixture());

      final progress = await sync.refreshNewest('cus-1');

      expect(remote.requests, [(10, null)]);
      expect(await stored(), hasLength(12));
      final visit = await (db.select(
        db.customerHistoryRecordTable,
      )..where((t) => t.serverId.equals(501))).getSingle();
      expect(visit.kind, 'visit');
      expect(visit.clientUuid, 'visit-uuid-501');
      expect(visit.customerId, 'cus-1');
      expect(visit.occurredAt, local('2026-11-20T12:00:00Z'));
      expect(visit.payload, contains('"notes":"Dejó en portería"'));
      expect(
        progress,
        CustomerHistoryProgress(
          lastFetchedAt: now,
          nextBefore: '2026-11-10T09:00:00Z',
        ),
      );
      expect(await sync.progress('cus-1'), progress);
    });

    test('a recent download is not repeated; an old one is', () async {
      remote
        ..answer(historyPageFixture())
        ..answer(historyPageFixture());
      await sync.refreshNewest('cus-1');

      now = now.add(const Duration(minutes: 4));
      await sync.refreshNewest('cus-1');
      expect(remote.requests, hasLength(1));

      now = now.add(const Duration(minutes: 2));
      final progress = await sync.refreshNewest('cus-1');
      expect(remote.requests, hasLength(2));
      expect(progress.lastFetchedAt, now);
      // The same records again replace their copies.
      expect(await stored(), hasLength(12));
    });

    test(
      'older pages follow the cursor until the server has no more',
      () async {
        remote
          ..answer(historyPageFixture())
          ..answer({
            ...emptyHistoryPage(),
            'data': {
              ...emptyHistoryPage()['data'] as Map<String, dynamic>,
              'visits': [
                {
                  'id': 400,
                  'client_uuid': null,
                  'customer_id': 10,
                  'outcome_id': 1,
                  'arrived_at': '2026-10-01T09:00:00Z',
                },
              ],
            },
            'meta': {'next_before': '2026-10-01T09:00:00Z'},
          })
          ..answer(emptyHistoryPage());
        final first = await sync.refreshNewest('cus-1');

        final second = await sync.downloadOlder('cus-1');
        expect(second.nextBefore, '2026-10-01T09:00:00Z');
        expect(second.fullyDownloaded, isFalse);
        expect(second.lastFetchedAt, first.lastFetchedAt);

        final last = await sync.downloadOlder('cus-1');
        expect(last.fullyDownloaded, isTrue);
        expect(last.nextBefore, isNull);
        expect(last.hasOlderPages, isFalse);
        expect(remote.requests, [
          (10, null),
          (10, '2026-11-10T09:00:00Z'),
          (10, '2026-10-01T09:00:00Z'),
        ]);
        expect(await stored(), hasLength(13));

        // Nothing older is asked for again.
        await sync.downloadOlder('cus-1');
        expect(remote.requests, hasLength(3));
      },
    );

    test('refreshing the newest page keeps how far older pages went', () async {
      remote
        ..answer(historyPageFixture())
        ..answer(emptyHistoryPage())
        ..answer(historyPageFixture());
      await sync.refreshNewest('cus-1');
      await sync.downloadOlder('cus-1');

      now = now.add(const Duration(hours: 1));
      final progress = await sync.refreshNewest('cus-1');

      expect(progress.fullyDownloaded, isTrue);
      expect(progress.nextBefore, isNull);
      expect(progress.lastFetchedAt, now);
    });

    test('a single page with no cursor is the whole history', () async {
      remote.answer(emptyHistoryPage());

      final progress = await sync.refreshNewest('cus-1');

      expect(progress.fullyDownloaded, isTrue);
      expect(progress.downloaded, isTrue);
      expect(await stored(), isEmpty);
    });

    test('a customer the server does not know yet asks for nothing and has '
        'nothing to download', () async {
      await db
          .into(db.customerTable)
          .insert(
            CustomerTableCompanion.insert(
              customerId: const Value('cus-new'),
              name: 'Nuevo',
            ),
          );

      final progress = await sync.refreshNewest('cus-new');

      expect(remote.requests, isEmpty);
      expect(progress.fullyDownloaded, isTrue);
      expect(await db.select(db.customerHistoryStateTable).get(), isEmpty);
    });

    test('a failed download stores nothing and keeps the state', () async {
      remote
        ..answer(historyPageFixture())
        ..answer(const CustomerHistoryOffline());
      final before = await sync.refreshNewest('cus-1');

      await expectLater(
        sync.downloadOlder('cus-1'),
        throwsA(isA<CustomerHistoryOffline>()),
      );

      expect(await sync.progress('cus-1'), before);
      expect(await stored(), hasLength(12));
    });
  });

  group('isolation from the day and the push queue', () {
    final today = DateTime(2026, 12, 9);
    String todayAt(int hour) =>
        DateTime(2026, 12, 9, hour).toUtc().toIso8601String();

    /// The driver's own day: a cash payment of 1000 and a cash sale of
    /// 1000 with its queued changes, a debt, custody and stock.
    Future<void> seedDriverDay() async {
      await db
          .into(db.saleTable)
          .insert(
            SaleTableCompanion.insert(
              saleId: const Value('sale-own'),
              customerId: 'cus-1',
              totalAmount: 1000,
              paymentMethod: 'cash',
              quantity: 1,
              shipping_amount: 0,
              saleDate: Value(DateTime(2026, 12, 9, 8)),
            ),
          );
      await db
          .into(db.paymentTable)
          .insert(
            PaymentTableCompanion.insert(
              paymentId: const Value('pay-own'),
              customerId: 'cus-1',
              amount: 1000,
              paymentMethod: 'EFECTIVO',
              saleId: const Value('sale-own'),
              createdAt: Value(DateTime(2026, 12, 9, 8)),
            ),
          );
      for (final (entity, id) in [
        ('sale', 'sale-own'),
        ('payment', 'pay-own'),
      ]) {
        await db
            .into(db.pendingChangeTable)
            .insert(
              PendingChangeTableCompanion.insert(
                entity: entity,
                entityId: id,
                action: 'insert',
              ),
            );
      }
      await db
          .into(db.customerBalanceTable)
          .insert(
            CustomerBalanceTableCompanion.insert(
              customerId: 'cus-1',
              currentBalance: const Value(2500),
            ),
          );
      await (db.update(db.productTable)
            ..where((t) => t.productId.equals('p-1')))
          .write(const ProductTableCompanion(stock: Value(30)));
    }

    /// Another driver's cash sale of 5200 with its payment and delivery,
    /// made today for the same customer.
    Map<String, dynamic> otherDriversToday() => {
      'data': {
        ...emptyHistoryPage()['data'] as Map<String, dynamic>,
        'sales': [
          {
            'id': 650,
            'client_uuid': 'other-device-sale',
            'customer_id': 10,
            'visit_id': null,
            'date': todayAt(9),
            'total': '5200.00',
            'is_credit_sale': false,
            'status': 'confirmed',
            'details': [
              {'id': 9, 'product_id': 77, 'quantity': 1, 'unit_price': '5200'},
            ],
          },
        ],
        'payments': [
          {
            'id': 750,
            'client_uuid': 'other-device-payment',
            'customer_id': 10,
            'visit_id': null,
            'sale_id': 650,
            'payment_method_id': 1,
            'amount': '5200.00',
            'paid_at': todayAt(9),
            'status': 'confirmed',
          },
        ],
        'container_movements': [
          {
            'id': 850,
            'client_uuid': null,
            'customer_id': 10,
            'sale_id': 650,
            'container_type_id': 1,
            'movement_type': 'DELIVERED',
            'quantity': 1,
            'created_at': todayAt(9),
          },
        ],
      },
      'meta': {'next_before': null},
      'message': null,
    };

    Future<Object> snapshot() async {
      final dayCash = DayCashRepository(db);
      final activity = DayActivityRepository(db);
      final sales = await activity.watchSales(today).first;
      return [
        await dayCash.watchCashCollected(today).first,
        (await dayCash.watchTransfers(today).first).length,
        (sales.count, sales.total, sales.collected, sales.owed),
        (await activity.watchContainerFlows(today).first).length,
        [
          for (final c in await db.select(db.pendingChangeTable).get())
            (c.pendingChangeId, c.entity, c.entityId, c.status),
        ],
        [for (final s in await db.select(db.saleTable).get()) s.saleId],
        [for (final p in await db.select(db.paymentTable).get()) p.paymentId],
        await db.select(db.containerMovementTable).get(),
        (await db.select(db.customerBalanceTable).getSingle()).currentBalance,
        await db.select(db.customerContainerBalanceTable).get(),
        await db.select(db.customerAccountEntryTable).get(),
        (await db.select(db.productTable).getSingle()).stock,
      ].toString();
    }

    test("another driver's sale and payment of today change nothing of "
        "today's cash, records, balances, stock nor the push queue", () async {
      await seedDriverDay();
      final before = await snapshot();
      expect(before, contains('1000'));

      remote.answer(otherDriversToday());
      await sync.refreshNewest('cus-1');

      expect(
        [for (final r in await stored()) (r.$1, r.$2)],
        unorderedEquals([
          ('sale', 650),
          ('payment', 750),
          ('container_movement', 850),
        ]),
      );
      expect(await snapshot(), before);
      expect(await DayCashRepository(db).watchCashCollected(today).first, 1000);
      expect(await db.select(db.pendingChangeTable).get(), hasLength(2));
    });
  });

  test('DownloadedRecordKind names its lists and instants as the contract '
      'does', () {
    expect(
      {for (final k in DownloadedRecordKind.values) k.listName: k.instantField},
      {
        'visits': 'arrived_at',
        'sales': 'date',
        'payments': 'paid_at',
        'container_movements': 'created_at',
        'rental_deliveries': 'date',
        'balance_corrections': 'corrected_at',
      },
    );
  });
}
