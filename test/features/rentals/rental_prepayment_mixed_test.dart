import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/history/data/repositories/day_cash.repository.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/data/repositories/rental_prepayment.repository.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/rentals/domain/rental_prepayment_rules.dart';
import 'package:app/features/rentals/domain/usecases/register_rental_prepayment.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/pull/rental_prepayment_applier.dart';
import 'package:app/features/sync/push/rental_prepayment_pusher.dart';

/// Field test 8, S4: a rental prepayment paid part in cash and part by
/// transfer ('MIXED'): both parts stored, pushed as `cash_amount` and
/// `transfer_amount` without `payment_method`, read back from the server,
/// and each part counted under its own method in the day's cash.
void main() {
  late AppDatabase db;
  late DriftRentalPrepaymentRepository repo;
  late DriftPendingChangeRepository queue;
  final at = DateTime(2026, 12, 7, 10, 30);
  var ids = 0;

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
    await db
        .into(db.customerRentalTable)
        .insert(
          CustomerRentalTableCompanion.insert(
            rentalId: const Value('r-1'),
            customerId: 'c-1',
            productId: 'rental',
            startedOn: const Value('2026-11-15'),
            nextChargeOn: const Value('2026-12-15'),
            chargeDay: const Value(15),
            fee: const Value(43000),
            serverId: const Value(80),
          ),
        );
  });
  tearDown(() => db.close());

  RegisterRentalPrepaymentUseCase useCase() => RegisterRentalPrepaymentUseCase(
    repo: repo,
    rentals: DriftRentalRepository(db),
    transaction: driftTransactionRunner(db),
    enabled: true,
    now: () => at,
    newId: () => 'pre-${++ids}',
  );

  Future<RentalPrepayment> prepayMixed(
    int periods, {
    required int? cash,
    required int? transfer,
    DateTime? transferDate,
  }) => useCase().execute(
    rentalId: 'r-1',
    periods: periods,
    method: RentalPrepaymentMethod.mixed,
    cashAmount: cash,
    transferAmount: transfer,
    transferDate: transferDate,
  );

  group('the model', () {
    test("'MIXED' reads as Mixto; the other wire names keep their meaning", () {
      expect(RentalPrepaymentMethod.mixed.wireName, 'MIXED');
      expect(RentalPrepaymentMethod.mixed.label, 'Mixto');
      expect(
        RentalPrepaymentMethod.fromWire('MIXED'),
        RentalPrepaymentMethod.mixed,
      );
      expect(
        RentalPrepaymentMethod.fromWire('mixed'),
        RentalPrepaymentMethod.mixed,
      );
      expect(
        RentalPrepaymentMethod.fromWire('TRANSFER'),
        RentalPrepaymentMethod.transfer,
      );
      expect(
        RentalPrepaymentMethod.fromWire('CASH'),
        RentalPrepaymentMethod.cash,
      );
      expect(
        RentalPrepaymentMethod.fromWire(null),
        RentalPrepaymentMethod.cash,
      );
    });

    RentalPrepayment of(
      RentalPrepaymentMethod method, {
      int? cash,
      int? transfer,
    }) => RentalPrepayment(
      id: 'p',
      rentalId: 'r-1',
      customerId: 'c-1',
      periods: 2,
      periodFee: 43000,
      amount: 86000,
      method: method,
      cashAmount: cash,
      transferAmount: transfer,
      recordedAt: at,
      status: RentalPrepaymentStatus.active,
    );

    test('amountIn gives what was paid by each method, like the server', () {
      final cash = of(RentalPrepaymentMethod.cash);
      expect(cash.amountIn(RentalPrepaymentMethod.cash), 86000);
      expect(cash.amountIn(RentalPrepaymentMethod.transfer), 0);

      final transfer = of(RentalPrepaymentMethod.transfer);
      expect(transfer.amountIn(RentalPrepaymentMethod.cash), 0);
      expect(transfer.amountIn(RentalPrepaymentMethod.transfer), 86000);

      final mixed = of(
        RentalPrepaymentMethod.mixed,
        cash: 50000,
        transfer: 36000,
      );
      expect(mixed.amountIn(RentalPrepaymentMethod.cash), 50000);
      expect(mixed.amountIn(RentalPrepaymentMethod.transfer), 36000);
      expect(mixed.amountIn(RentalPrepaymentMethod.mixed), 86000);
    });
  });

  group('the use case', () {
    test('stores both parts of a mixed prepayment and queues them', () async {
      final p = await prepayMixed(
        2,
        cash: 50000,
        transfer: 36000,
        transferDate: DateTime(2026, 12, 6, 15),
      );

      expect(p.method, RentalPrepaymentMethod.mixed);
      expect(p.amount, 86000);
      expect(p.cashAmount, 50000);
      expect(p.transferAmount, 36000);
      expect(p.transferDate, DateTime(2026, 12, 6));
      final row = await db.select(db.rentalPrepaymentTable).getSingle();
      expect(row.paymentMethod, 'MIXED');
      expect(row.cashAmount, 50000);
      expect(row.transferAmount, 36000);
      expect(row.transferDate, '2026-12-06');
      final stored = await repo.find('pre-1');
      expect(stored!.cashAmount, 50000);
      expect(stored.transferAmount, 36000);
      final pending = (await queue.getPending()).single;
      expect(pending.payload!['cashAmount'], 50000);
      expect(pending.payload!['transferAmount'], 36000);
    });

    test('a single method stores no parts', () async {
      final p = await useCase().execute(
        rentalId: 'r-1',
        periods: 1,
        method: RentalPrepaymentMethod.cash,
        cashAmount: 1,
        transferAmount: 2,
      );

      expect([p.cashAmount, p.transferAmount], [null, null]);
      final row = await db.select(db.rentalPrepaymentTable).getSingle();
      expect([row.cashAmount, row.transferAmount], [null, null]);
      expect(
        (await queue.getPending()).single.payload!.containsKey('cashAmount'),
        isFalse,
      );
    });

    test('mixed parts that miss one part or do not add up to the total are '
        'refused, storing and queuing nothing', () async {
      for (final (cash, transfer, message) in [
        (null, 43000, RentalPrepaymentRules.mixedPartsRequired),
        (43000, 0, RentalPrepaymentRules.mixedPartsRequired),
        (-1, 43001, RentalPrepaymentRules.mixedPartsRequired),
        (20000, 20000, RentalPrepaymentRules.mixedMismatch),
        (30000, 20000, RentalPrepaymentRules.mixedMismatch),
      ]) {
        await expectLater(
          prepayMixed(1, cash: cash, transfer: transfer),
          throwsA(
            isA<ValidationFailure>().having(
              (f) => f.message,
              'message',
              message,
            ),
          ),
        );
      }
      expect(await db.select(db.rentalPrepaymentTable).get(), isEmpty);
      expect(await queue.getPending(), isEmpty);
    });
  });

  group('the push', () {
    Future<List<Map<String, Object?>>> bodies() async {
      final plan = await RentalPrepaymentPusher(
        db,
        today: () => at,
      ).plan(await queue.getPending());
      return [for (final r in plan.records) r.body];
    }

    test('a mixed prepayment sends cash_amount and transfer_amount and no '
        'payment_method', () async {
      await prepayMixed(
        2,
        cash: 50000,
        transfer: 36000,
        transferDate: DateTime(2026, 12, 6),
      );

      expect(await bodies(), [
        {
          'uuid': 'pre-1',
          'customer_rental_id': 80,
          'periods': 2,
          'amount': 86000,
          'cash_amount': 50000,
          'transfer_amount': 36000,
          'transfer_date': '2026-12-06',
          'recorded_at': at.toUtc().toIso8601String(),
        },
      ]);
    });

    test('a single method still sends payment_method and no parts', () async {
      await useCase().execute(
        rentalId: 'r-1',
        periods: 1,
        method: RentalPrepaymentMethod.cash,
      );

      expect(await bodies(), [
        {
          'uuid': 'pre-1',
          'customer_rental_id': 80,
          'periods': 1,
          'amount': 43000,
          'payment_method': 'CASH',
          'recorded_at': at.toUtc().toIso8601String(),
        },
      ]);
    });
  });

  group('the download', () {
    Map<String, Object?> row(
      int id,
      String method, {
      Object? cash,
      Object? transfer,
    }) => {
      'id': id,
      'uuid': 'office-$id',
      'customer_rental_id': 80,
      'periods': 2,
      'period_fee': '43000.00',
      'amount': '86000.00',
      'payment_method': method,
      'cash_amount': cash,
      'transfer_amount': transfer,
      'transfer_date': null,
      'recorded_at': '2026-12-07T12:00:00.000000Z',
      'status': 'active',
      'consumed_periods': 0,
    };

    test(
      'a MIXED row keeps both parts; a single-method row keeps none',
      () async {
        await RentalPrepaymentApplier(db).storeAll([
          row(1, 'MIXED', cash: '50000.00', transfer: '36000.00'),
          row(2, 'TRANSFER'),
        ]);

        final mixed = (await repo.find('office-1'))!;
        expect(mixed.method, RentalPrepaymentMethod.mixed);
        expect(mixed.cashAmount, 50000);
        expect(mixed.transferAmount, 36000);
        final transfer = (await repo.find('office-2'))!;
        expect(transfer.method, RentalPrepaymentMethod.transfer);
        expect([transfer.cashAmount, transfer.transferAmount], [null, null]);
      },
    );
  });

  group('the day cash', () {
    Future<void> prepaid(
      String id,
      String method,
      int amount, {
      int? cash,
      int? transfer,
      bool cancelled = false,
    }) => db
        .into(db.rentalPrepaymentTable)
        .insert(
          RentalPrepaymentTableCompanion.insert(
            prepaymentId: Value(id),
            rentalId: 'r-1',
            customerId: 'c-1',
            periods: 1,
            periodFee: amount,
            amount: amount,
            paymentMethod: method,
            cashAmount: Value(cash),
            transferAmount: Value(transfer),
            recordedAt: at,
            cancelledAt: Value(cancelled ? at : null),
          ),
        );

    test('the cash prepaid today counts only the cash part of a mixed one, '
        'and the transfers only its transfer part', () async {
      await prepaid('cash', 'CASH', 43000);
      await prepaid('transfer', 'TRANSFER', 21500);
      await prepaid('mixed', 'MIXED', 86000, cash: 50000, transfer: 36000);
      await prepaid(
        'void',
        'MIXED',
        86000,
        cash: 1000,
        transfer: 85000,
        cancelled: true,
      );
      final days = DayCashRepository(db);

      expect(await days.watchCashRentalPrepayments(at).first, 43000 + 50000);
      final transfers = await days.watchTransfers(at).first;
      expect(transfers.map((t) => t.amount), unorderedEquals([21500, 36000]));
    });
  });
}
