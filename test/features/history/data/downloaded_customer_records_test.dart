import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/balance_corrections/domain/models/balance_correction.dart';
import 'package:app/features/history/data/remote/customer_history_remote.dart';
import 'package:app/features/history/data/repositories/customer_history_cache.dart';
import 'package:app/features/history/data/repositories/history.repository.dart';
import 'package:app/features/history/domain/last_visit.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/domain/previous_visit.dart';
import 'package:app/features/history/presentation/providers/last_visit_provider.dart';
import 'package:app/features/history/presentation/providers/previous_visit_provider.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sync/push/container_movement_pusher.dart';

import 'customer_history_fixture.dart';
import 'drift_customer_records_test.dart' show seedBootstrappedRecords;

/// S3: the customer's records are the device's merged with the downloaded
/// server history, newest first, where the device's copy of a record wins;
/// the previous visit reads through the same merge.
void main() {
  late AppDatabase db;
  late DriftHistoryRepository repository;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repository = DriftHistoryRepository(db);
  });
  tearDown(() => db.close());

  Future<void> download([CustomerHistoryPage? page]) => CustomerHistoryCache(
    db,
  ).storeRecords('cus-1', (page ?? parsedFixture()).records);

  Future<List<CustomerRecord>> records({int? limit}) =>
      repository.watchCustomerRecords('cus-1', limit: limit).first;

  String server(DownloadedRecordKind kind, int id) =>
      'server:${kind.wireName}:$id';

  group('downloaded records', () {
    setUp(() async {
      await seedHistoryCatalogs(db);
      await download();
    });

    test('are listed as the kinds the device lists, newest first, '
        'without the reversal', () async {
      final listed = await records();

      expect(
        [for (final r in listed) (r.type, r.id)],
        [
          (
            CustomerRecordType.balanceCorrection,
            server(DownloadedRecordKind.balanceCorrection, 1001),
          ),
          // 804 and 602 tie: the higher server id first.
          (
            CustomerRecordType.containerMovement,
            server(DownloadedRecordKind.containerMovement, 804),
          ),
          (CustomerRecordType.sale, server(DownloadedRecordKind.sale, 602)),
          (
            CustomerRecordType.payment,
            server(DownloadedRecordKind.payment, 701),
          ),
          (
            CustomerRecordType.containerMovement,
            server(DownloadedRecordKind.containerMovement, 802),
          ),
          // 601 and 801 tie: the higher server id first.
          (
            CustomerRecordType.containerMovement,
            server(DownloadedRecordKind.containerMovement, 801),
          ),
          (CustomerRecordType.sale, server(DownloadedRecordKind.sale, 601)),
          (CustomerRecordType.visit, server(DownloadedRecordKind.visit, 501)),
          (
            CustomerRecordType.rentalDelivery,
            server(DownloadedRecordKind.rentalDelivery, 901),
          ),
          (CustomerRecordType.visit, server(DownloadedRecordKind.visit, 503)),
          (CustomerRecordType.visit, server(DownloadedRecordKind.visit, 502)),
        ],
      );
      expect(listed.every((r) => r.isDownloaded), isTrue);
    });

    test('carry what the history shows of each kind', () async {
      final byId = {for (final r in await records()) r.id: r};
      final visitId = server(DownloadedRecordKind.visit, 501);

      final visit = byId[visitId]!;
      expect(visit.date, local('2026-11-20T12:00:00Z'));
      expect(visit.outcomeName, 'Entregado');
      expect(visit.outcomeCode, 'delivered');
      expect(visit.observations, 'Dejó en portería');

      final sale = byId[server(DownloadedRecordKind.sale, 601)]!;
      expect(sale.amount, 10400);
      expect(sale.isCancelled, isFalse);
      expect(sale.visitId, visitId);
      expect(sale.saleMethod, PaymentMethod.transfer);
      expect(
        [for (final i in sale.saleItems) (i.quantity, i.productName)],
        [(2, 'Agua 20L')],
      );

      final cancelled = byId[server(DownloadedRecordKind.sale, 602)]!;
      expect(cancelled.isCancelled, isTrue);
      expect(cancelled.amount, 5200);

      final payment = byId[server(DownloadedRecordKind.payment, 701)]!;
      expect(payment.amount, 10400);
      expect(payment.paymentType, PaymentType.transfer);
      expect(payment.transferDate, DateTime(2026, 11, 19));
      expect(payment.visitId, visitId);
      expect(payment.saleId, server(DownloadedRecordKind.sale, 601));

      final delivered =
          byId[server(DownloadedRecordKind.containerMovement, 801)]!;
      expect(
        (
          delivered.containerType,
          delivered.deliveredQuantity,
          delivered.returnedQuantity,
          delivered.visitId,
          delivered.saleId,
          delivered.isCancelled,
        ),
        ('B20', 2, 0, visitId, server(DownloadedRecordKind.sale, 601), false),
      );
      final returned =
          byId[server(DownloadedRecordKind.containerMovement, 802)]!;
      expect((returned.deliveredQuantity, returned.returnedQuantity), (0, 3));
      // Reversed with its cancelled sale.
      expect(
        byId[server(DownloadedRecordKind.containerMovement, 804)]!.isCancelled,
        isTrue,
      );

      final delivery = byId[server(DownloadedRecordKind.rentalDelivery, 901)]!;
      expect(delivery.visitId, isNull);
      expect(delivery.isCancelled, isFalse);
      expect(
        [for (final i in delivery.saleItems) (i.quantity, i.productName)],
        [(3, 'Agua 20L')],
      );

      final correction =
          byId[server(DownloadedRecordKind.balanceCorrection, 1001)]!;
      expect(
        (
          correction.correctionTarget,
          correction.containerType,
          correction.seenBalance,
          correction.countedBalance,
          correction.observations,
        ),
        (BalanceTarget.containers, 'B20', 3, 5, 'Conteo en el depósito'),
      );

      expect(
        byId[server(DownloadedRecordKind.visit, 502)]!.outcomeName,
        'Ausente',
      );
    });

    test('are never cancellable from the profile, even of today', () async {
      final listed = await records();

      expect(listed.where((r) => r.isCancellableOn(r.date)), isEmpty);
      // Same off-route delivery read as the device's own would be.
      final delivery = listed.firstWhere(
        (r) => r.type == CustomerRecordType.rentalDelivery,
      );
      expect(
        CustomerRecord(
          id: delivery.id,
          type: delivery.type,
          date: delivery.date,
        ).isCancellableOn(delivery.date),
        isTrue,
      );
    });

    test('the limit applies to the merged list', () async {
      expect(
        [for (final r in await records(limit: 3)) r.id],
        [
          server(DownloadedRecordKind.balanceCorrection, 1001),
          server(DownloadedRecordKind.containerMovement, 804),
          server(DownloadedRecordKind.sale, 602),
        ],
      );
    });

    test('a new download updates the list', () async {
      final updates = repository
          .watchCustomerRecords('cus-1')
          .map((r) => r.length);
      final seen = <int>[];
      final sub = updates.listen(seen.add);
      await pumpEventQueue();

      await CustomerHistoryCache(db).storeRecords(
        'cus-1',
        CustomerHistoryPage.fromJson({
          ...emptyHistoryPage(),
          'data': {
            ...emptyHistoryPage()['data'] as Map<String, dynamic>,
            'visits': [
              {'id': 400, 'arrived_at': '2026-10-01T09:00:00Z'},
            ],
          },
        }).records,
      );
      await pumpEventQueue();

      expect(seen, [11, 12]);
      // The generator's cancel only completes once its table listener
      // does; nothing waits for it, as with a provider's.
      unawaited(sub.cancel());
    });
  });

  group("the device's copy wins", () {
    setUp(() async {
      await seedHistoryCatalogs(db);
      await db
          .into(db.routeTable)
          .insert(
            RouteTableCompanion.insert(
              routeId: const Value('r-1'),
              route_date: '2026-11-20',
            ),
          );
      await db
          .into(db.routeStopTable)
          .insert(
            RouteStopTableCompanion.insert(
              routeStopId: const Value('stop-1'),
              routeId: 'r-1',
              customerId: 'cus-1',
              sequence: 1,
              scheduledAt: DateTime(2026, 11, 20, 9),
            ),
          );
      // The visit this device recorded and sent: no server id yet, its id
      // is the client uuid the server keeps.
      await db
          .into(db.visitTable)
          .insert(
            VisitTableCompanion.insert(
              visitId: const Value('visit-uuid-501'),
              routeStopId: 'stop-1',
              customerId: 'cus-1',
              visitType: 'visit',
              outcomeId: const Value(1),
              arrived_at: local('2026-11-20T12:00:00Z'),
            ),
          );
      // The sale the bootstrap linked to server sale 601.
      await db
          .into(db.saleTable)
          .insert(
            SaleTableCompanion.insert(
              saleId: const Value('sale-local'),
              customerId: 'cus-1',
              totalAmount: 10400,
              paymentMethod: 'transfer',
              quantity: 2,
              shipping_amount: 0,
              visitId: const Value('stop-1'),
              saleDate: Value(local('2026-11-20T12:05:00Z')),
              serverId: const Value(601),
            ),
          );
      // A movement whose delivery the server keeps as 801 and whose
      // return half travels under its derived uuid.
      await db
          .into(db.containerMovementTable)
          .insert(
            ContainerMovementTableCompanion.insert(
              containerMovementId: const Value('mov-local'),
              customerId: 'cus-1',
              containerType: 'B20',
              deliveredQuantity: 2,
              returnedQuantity: 3,
              visitId: const Value('stop-1'),
              saleId: const Value('sale-local'),
              createdAt: Value(local('2026-11-20T12:05:00Z')),
              serverId: const Value(801),
            ),
          );
      final fixture = historyPageFixture();
      final movements =
          (fixture['data'] as Map<String, dynamic>)['container_movements']
              as List;
      (movements.firstWhere((m) => m['id'] == 802)
              as Map<String, dynamic>)['client_uuid'] =
          ContainerMovementPusher.returnUuid('mov-local');
      await download(CustomerHistoryPage.fromJson(fixture));
    });

    test('by server id or client uuid, and downloaded records link to '
        'it', () async {
      final listed = await records();
      final ids = [for (final r in listed) r.id];

      expect(ids, containsAll(['visit-uuid-501', 'sale-local', 'mov-local']));
      expect(
        ids,
        isNot(
          anyOf(
            contains(server(DownloadedRecordKind.visit, 501)),
            contains(server(DownloadedRecordKind.sale, 601)),
            contains(server(DownloadedRecordKind.containerMovement, 801)),
            contains(server(DownloadedRecordKind.containerMovement, 802)),
          ),
        ),
      );
      expect(listed, hasLength(11 - 4 + 3));
      final payment = listed.firstWhere(
        (r) => r.id == server(DownloadedRecordKind.payment, 701),
      );
      expect(payment.saleId, 'sale-local');
      expect(payment.visitId, 'stop-1');
      expect(
        listed.firstWhere((r) => r.id == 'sale-local').isDownloaded,
        isFalse,
      );
    });

    test('the previous visit groups downloaded records with the '
        "device's visit", () async {
      final visit = previousVisitOf(await records())!;

      expect(visit.date, local('2026-11-20T12:00:00Z'));
      expect(visit.stopId, 'stop-1');
      expect(visit.outcomeName, 'Entregado');
      expect(
        [for (final s in visit.sales) s.id],
        ['sale-local', server(DownloadedRecordKind.sale, 602)],
      );
      expect(
        [for (final p in visit.payments) p.id],
        [server(DownloadedRecordKind.payment, 701)],
      );
      expect([for (final r in visit.returns) r.id], ['mov-local']);
    });
  });

  group('previous and last visit providers', () {
    setUp(() async {
      await seedHistoryCatalogs(db);
      await download();
    });

    test('read the downloaded history through the merge', () async {
      final container = ProviderContainer.test(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      const query = (customerId: 'cus-1', currentStopId: null);

      container.listen(previousVisitProvider(query), (_, _) {});
      container.listen(lastVisitProvider(query), (_, _) {});
      final previous = await container.read(
        previousVisitProvider(query).future,
      );
      final last = await container.read(lastVisitProvider(query).future);

      expect(previous!.date, local('2026-11-20T12:00:00Z'));
      expect(previous.outcomeName, 'Entregado');
      expect(
        [for (final s in previous.sales) s.id],
        [
          server(DownloadedRecordKind.sale, 601),
          server(DownloadedRecordKind.sale, 602),
        ],
      );
      expect([for (final r in previous.returns) r.returnedQuantity], [3]);
      expect(previous.hasSales, isTrue);
      expect(last, isA<LastVisit>());
      expect(
        [for (final i in last!.items) (i.quantity, i.productName)],
        [(2, 'Agua 20L')],
      );
    });
  });

  test('with no downloaded history the records are the device\'s, as '
      'before', () async {
    await seedBootstrappedRecords(db);

    final listed = await repository.watchCustomerRecords('cus-1').first;

    expect(listed, isNotEmpty);
    expect(listed.any((r) => r.isDownloaded), isFalse);
    final localIds = {
      for (final v in await db.select(db.visitTable).get())
        if (v.customerId == 'cus-1') v.visitId,
      for (final s in await db.select(db.saleTable).get())
        if (s.customerId == 'cus-1') s.saleId,
      for (final p in await db.select(db.paymentTable).get())
        if (p.customerId == 'cus-1') p.paymentId,
      for (final m in await db.select(db.containerMovementTable).get())
        if (m.customerId == 'cus-1' && m.reversesMovementId == null)
          m.containerMovementId,
      for (final d in await db.select(db.rentalDeliveryTable).get())
        if (d.customerId == 'cus-1') d.rentalDeliveryId,
    };
    expect({for (final r in listed) r.id}, localIds);
    expect(listed.map((r) => r.date).toList(), [
      ...listed.map((r) => r.date).toList()..sort((a, b) => b.compareTo(a)),
    ]);
  });
}
