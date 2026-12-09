import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/history/data/repositories/day_activity.repository.dart';
import 'package:app/features/history/domain/models/day_activity.dart';
import 'package:app/features/sales/data/database/record_status.dart';

/// S8: the history summarizes each filter's own kind for the day: the sales
/// (total, collected at the sale and left fiado), the visits (with and
/// without a sale) and the containers delivered and returned per type,
/// never counting cancelled records nor another day's.
void main() {
  late AppDatabase db;
  late DayActivityRepository repository;
  final now = DateTime(2026, 12, 9, 18);
  final earlier = DateTime(2026, 12, 9, 10);
  final yesterday = DateTime(2026, 12, 8, 23, 59);
  final tomorrow = DateTime(2026, 12, 10, 0, 1);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repository = DayActivityRepository(db);
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-1'),
            name: 'Ana',
          ),
        );
    await db
        .into(db.routeTable)
        .insert(
          RouteTableCompanion.insert(
            routeId: const drift.Value('r-1'),
            route_date: '2026-12-09',
          ),
        );
    await db
        .into(db.routeStopTable)
        .insert(
          RouteStopTableCompanion.insert(
            routeStopId: const drift.Value('stop-1'),
            routeId: 'r-1',
            customerId: 'c-1',
            sequence: 1,
            scheduledAt: earlier,
          ),
        );
  });
  tearDown(() => db.close());

  Future<void> sale(
    String id,
    int total,
    String method, {
    DateTime? at,
    int? cash,
    int? transfer,
    int creditApplied = 0,
    String? visitId,
    bool cancelled = false,
    bool cancelledAtOnly = false,
  }) => db
      .into(db.saleTable)
      .insert(
        SaleTableCompanion.insert(
          saleId: drift.Value(id),
          customerId: 'c-1',
          totalAmount: total,
          paymentMethod: method,
          quantity: 1,
          shipping_amount: 0,
          saleDate: drift.Value(at ?? earlier),
          cashAmount: drift.Value(cash),
          transferAmount: drift.Value(transfer),
          creditApplied: drift.Value(creditApplied),
          visitId: drift.Value(visitId),
          status: drift.Value(
            cancelled ? RecordStatus.cancelled : RecordStatus.confirmed,
          ),
          cancelledAt: drift.Value(cancelled || cancelledAtOnly ? now : null),
        ),
      );

  Future<void> visit(String id, {DateTime? at}) => db
      .into(db.visitTable)
      .insert(
        VisitTableCompanion.insert(
          visitId: drift.Value(id),
          routeStopId: 'stop-1',
          customerId: 'c-1',
          visitType: 'visit',
          arrived_at: at ?? earlier,
        ),
      );

  Future<void> movement(
    String id,
    String type, {
    int delivered = 0,
    int returned = 0,
    DateTime? at,
    String? saleId,
    String? rentalDeliveryId,
    String? reverses,
  }) => db
      .into(db.containerMovementTable)
      .insert(
        ContainerMovementTableCompanion.insert(
          containerMovementId: drift.Value(id),
          customerId: 'c-1',
          containerType: type,
          deliveredQuantity: delivered,
          returnedQuantity: returned,
          createdAt: drift.Value(at ?? earlier),
          saleId: drift.Value(saleId),
          rentalDeliveryId: drift.Value(rentalDeliveryId),
          reversesMovementId: drift.Value(reverses),
        ),
      );

  group('sales', () {
    Future<DaySales> sales() => repository.watchSales(now).first;

    test('without sales it is all zero', () async {
      expect(await sales(), const DaySales());
    });

    test('splits the total into collected at the sale and fiado', () async {
      // Paid in full in cash and by transfer.
      await sale('cash', 10000, 'cash');
      await sale('transfer', 8000, 'transfer');
      // Mixed: 3000 cash + 2000 transfer of 6000, 1000 left owed.
      await sale('mixed', 6000, 'mixed', cash: 3000, transfer: 2000);
      // Partial cash: 4000 of 7000, 3000 left owed.
      await sale('partial', 7000, 'cash', cash: 4000);
      // Fiado entirely.
      await sale('credit', 5000, 'credit');

      expect(
        await sales(),
        const DaySales(
          count: 5,
          total: 36000,
          collected: 10000 + 8000 + 5000 + 4000,
          owed: 1000 + 3000 + 5000,
        ),
      );
    });

    test('the credit in favor a sale consumed is neither collected nor '
        'fiado', () async {
      await sale('credit-in-favor', 5000, 'cash', creditApplied: 2000);

      expect(
        await sales(),
        const DaySales(count: 1, total: 5000, collected: 3000, owed: 0),
      );
    });

    test('cancelled sales and other days\' sales do not count', () async {
      await sale('today', 5000, 'credit');
      await sale('void', 9000, 'cash', cancelled: true);
      await sale('void-at', 9000, 'cash', cancelledAtOnly: true);
      await sale('yesterday', 9000, 'cash', at: yesterday);
      await sale('tomorrow', 9000, 'cash', at: tomorrow);

      expect(
        await sales(),
        const DaySales(count: 1, total: 5000, collected: 0, owed: 5000),
      );
    });

    test('a new sale is read again', () async {
      final emitted = repository.watchSales(now);
      final values = <DaySales>[];
      final sub = emitted.listen(values.add);
      addTearDown(sub.cancel);
      await pumpEventQueue();

      await sale('cash', 1000, 'cash');
      await pumpEventQueue();

      expect(
        values.last,
        const DaySales(count: 1, total: 1000, collected: 1000),
      );
    });
  });

  group('visits', () {
    Future<DayVisits> visits() => repository.watchVisits(now).first;

    test('counts today\'s visits with and without a sale', () async {
      await visit('v-sold');
      await visit('v-sold-twice');
      await visit('v-empty');
      await visit('v-void-sale');
      await sale('s-1', 1000, 'cash', visitId: 'v-sold');
      await sale('s-2', 1000, 'cash', visitId: 'v-sold-twice');
      await sale('s-3', 1000, 'credit', visitId: 'v-sold-twice');
      // Only a cancelled sale: a visit without a sale.
      await sale(
        's-void',
        1000,
        'cash',
        visitId: 'v-void-sale',
        cancelled: true,
      );

      final day = await visits();
      expect(day, const DayVisits(total: 4, withSale: 2));
      expect(day.withoutSale, 2);
    });

    test('other days\' visits do not count', () async {
      await visit('v-today');
      await visit('v-yesterday', at: yesterday);
      await visit('v-tomorrow', at: tomorrow);
      await sale('s-old', 1000, 'cash', visitId: 'v-yesterday', at: yesterday);

      expect(await visits(), const DayVisits(total: 1));
    });
  });

  group('containers', () {
    Future<List<DayContainerFlow>> flows() =>
        repository.watchContainerFlows(now).first;

    test('adds up delivered and returned per type, one row per type that '
        'moved', () async {
      await movement('m-1', 'B20', delivered: 4, returned: 2);
      await movement('m-2', 'B20', delivered: 1, returned: 3);
      await movement('m-3', 'SIFON', returned: 6);
      await movement('m-4', 'B12');

      expect(await flows(), const [
        DayContainerFlow(code: 'B20', label: 'B20', delivered: 5, returned: 5),
        DayContainerFlow(code: 'SIFON', label: 'SIFON', returned: 6),
      ]);
    });

    test(
      'reversed, cancelled and other days\' movements do not count',
      () async {
        await sale('void-sale', 1000, 'cash', cancelled: true);
        await db
            .into(db.rentalDeliveryTable)
            .insert(
              RentalDeliveryTableCompanion.insert(
                rentalDeliveryId: const drift.Value('void-delivery'),
                customerId: 'c-1',
                cancelledAt: drift.Value(now),
              ),
            );
        await movement('kept', 'B20', delivered: 2, returned: 1);
        await movement(
          'of-void-sale',
          'B20',
          delivered: 7,
          saleId: 'void-sale',
        );
        await movement(
          'of-void-delivery',
          'B20',
          delivered: 7,
          rentalDeliveryId: 'void-delivery',
        );
        await movement('reversed', 'B20', delivered: 9, returned: 9);
        await movement(
          'reversal',
          'B20',
          delivered: -9,
          returned: -9,
          reverses: 'reversed',
        );
        await movement('yesterday', 'B20', delivered: 5, at: yesterday);
        await movement('tomorrow', 'B20', delivered: 5, at: tomorrow);

        expect(await flows(), const [
          DayContainerFlow(
            code: 'B20',
            label: 'B20',
            delivered: 2,
            returned: 1,
          ),
        ]);
      },
    );
  });
}
