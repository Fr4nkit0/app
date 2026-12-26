// Regression tests for field test 8, S4 (mixed rental prepayment): rejected
// parts and sums store nothing, exact push keys, mixed downloads feed the
// cash and transfer totals.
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

  Future<(int, int)> counts() async => (
    (await db.select(db.rentalPrepaymentTable).get()).length,
    (await queue.getPending()).length,
  );

  group('use case', () {
    for (final (cash, transfer) in [
      (null, 86000),
      (86000, null),
      (0, 86000),
      (86000, 0),
      (-1, 86001),
    ]) {
      test(
        'parts ($cash, $transfer) -> mixedPartsRequired, nothing stored',
        () async {
          await expectLater(
            prepayMixed(2, cash: cash, transfer: transfer),
            throwsA(
              isA<ValidationFailure>().having(
                (f) => f.message,
                'message',
                RentalPrepaymentRules.mixedPartsRequired,
              ),
            ),
          );
          expect(await counts(), (0, 0));
        },
      );
    }
    for (final (cash, transfer) in [(50000, 35999), (50000, 36001), (1, 1)]) {
      test('parts ($cash, $transfer) off total -> mixedMismatch, nothing '
          'stored', () async {
        await expectLater(
          prepayMixed(2, cash: cash, transfer: transfer),
          throwsA(
            isA<ValidationFailure>().having(
              (f) => f.message,
              'message',
              RentalPrepaymentRules.mixedMismatch,
            ),
          ),
        );
        expect(await counts(), (0, 0));
      });
    }
    test('boundary parts 1 + 85999 accepted and stored atomically', () async {
      final p = await prepayMixed(2, cash: 1, transfer: 85999);
      expect([p.cashAmount, p.transferAmount, p.amount], [1, 85999, 86000]);
      expect(await counts(), (1, 1));
    });
    test('a single method given parts stores none', () async {
      final p = await useCase().execute(
        rentalId: 'r-1',
        periods: 1,
        method: RentalPrepaymentMethod.transfer,
        cashAmount: 10,
        transferAmount: 20,
      );
      expect([p.cashAmount, p.transferAmount], [null, null]);
      final row = await db.select(db.rentalPrepaymentTable).getSingle();
      expect(
        [row.paymentMethod, row.cashAmount, row.transferAmount],
        ['TRANSFER', null, null],
      );
    });
  });

  group('push', () {
    test('mixed without transfer date: exact keys, parts add up', () async {
      await prepayMixed(3, cash: 100000, transfer: 29000);
      final plan = await RentalPrepaymentPusher(
        db,
        today: () => at,
      ).plan(await queue.getPending());
      final body = plan.records.single.body;
      expect(body.keys.toSet(), {
        'uuid',
        'customer_rental_id',
        'periods',
        'amount',
        'cash_amount',
        'transfer_amount',
        'recorded_at',
      });
      expect(
        (body['cash_amount'] as int) + (body['transfer_amount'] as int),
        body['amount'],
      );
      expect(body.containsKey('payment_method'), isFalse);
    });
  });

  group('download', () {
    Map<String, Object?> row(
      int id,
      Object method,
      Object? cash,
      Object? transfer,
    ) => {
      'id': id,
      'uuid': 'office-$id',
      'customer_rental_id': 80,
      'periods': 2,
      'period_fee': 43000,
      'amount': 86000,
      'payment_method': method,
      'cash_amount': cash,
      'transfer_amount': transfer,
      'transfer_date': null,
      'recorded_at': at.toUtc().toIso8601String(),
      'status': 'active',
      'consumed_periods': 0,
    };

    test('MIXED with numeric parts (int and double), lowercase too; single '
        'with parts present keeps none; day cash splits', () async {
      await RentalPrepaymentApplier(db).storeAll([
        row(1, 'MIXED', 50000, 36000.0),
        row(2, 'mixed', '1000.00', 85000),
        row(3, 'CASH', '5.00', '6.00'),
      ]);
      final a = (await repo.find('office-1'))!;
      expect(
        [a.method, a.cashAmount, a.transferAmount],
        [RentalPrepaymentMethod.mixed, 50000, 36000],
      );
      final b = (await repo.find('office-2'))!;
      expect(
        [b.method, b.cashAmount, b.transferAmount],
        [RentalPrepaymentMethod.mixed, 1000, 85000],
      );
      final c = (await repo.find('office-3'))!;
      expect(
        [c.method, c.cashAmount, c.transferAmount],
        [RentalPrepaymentMethod.cash, null, null],
      );
      final days = DayCashRepository(db);
      expect(
        await days.watchCashRentalPrepayments(at).first,
        50000 + 1000 + 86000,
      );
      expect(
        (await days.watchTransfers(at).first).map((t) => t.amount),
        unorderedEquals([36000, 85000]),
      );
    });
  });
}
