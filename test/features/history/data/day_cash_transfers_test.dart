import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/history/data/repositories/day_cash.repository.dart';
import 'package:app/features/history/domain/models/day_transfer.dart';

/// S3: the cash close lists the day's transfers (payments and rental
/// prepayments paid by transfer), counted on the day they were collected,
/// never the cancelled ones; the cash totals do not change.
void main() {
  late AppDatabase db;
  late DayCashRepository repository;
  final now = DateTime(2026, 12, 7, 18);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repository = DayCashRepository(db);
    for (final (id, name) in [('c-1', 'Ana'), ('c-2', 'Beto')]) {
      await db
          .into(db.customerTable)
          .insert(
            CustomerTableCompanion.insert(
              customerId: drift.Value(id),
              name: name,
            ),
          );
    }
  });
  tearDown(() => db.close());

  Future<void> pay(
    String id,
    int amount, {
    String customerId = 'c-1',
    String method = 'TRANSFERENCIA',
    DateTime? at,
    DateTime? transferDate,
    bool cancelled = false,
    bool cancelledAtOnly = false,
  }) => db
      .into(db.paymentTable)
      .insert(
        PaymentTableCompanion.insert(
          paymentId: drift.Value(id),
          customerId: customerId,
          amount: amount,
          paymentMethod: method,
          createdAt: drift.Value(at ?? now.subtract(const Duration(hours: 2))),
          status: drift.Value(cancelled ? 'CANCELLED' : 'CONFIRMED'),
          cancelledAt: drift.Value(cancelled || cancelledAtOnly ? now : null),
          transferDate: drift.Value(transferDate),
        ),
      );

  Future<void> prepaid(
    String id,
    int amount, {
    String method = 'TRANSFER',
    DateTime? at,
    String? transferDate,
    bool cancelled = false,
  }) => db
      .into(db.rentalPrepaymentTable)
      .insert(
        RentalPrepaymentTableCompanion.insert(
          prepaymentId: drift.Value(id),
          rentalId: 'r-1',
          customerId: 'c-2',
          periods: 1,
          periodFee: amount,
          amount: amount,
          paymentMethod: method,
          transferDate: drift.Value(transferDate),
          recordedAt: at ?? now.subtract(const Duration(hours: 1)),
          cancelledAt: drift.Value(cancelled ? now : null),
        ),
      );

  Future<List<DayTransfer>> transfers() => repository.watchTransfers(now).first;

  test('a transfer payment collected today counts', () async {
    await pay('t-1', 9000, transferDate: DateTime(2026, 12, 5));

    final listed = await transfers();
    expect(listed.map(_view), [('Ana', 9000, DateTime(2026, 12, 5))]);
    expect(listed.single.collectedAt, now.subtract(const Duration(hours: 2)));
  });

  test('without a transfer date it falls back to the collection day', () async {
    await pay('t-1', 9000);

    final listed = await transfers();
    expect(listed.single.transferredOn, DateTime(2026, 12, 7));
  });

  test('cash, cancelled and other days\' transfers do not count', () async {
    await pay('cash', 5000, method: 'EFECTIVO');
    await pay('void', 4000, cancelled: true);
    await pay('void-at', 4000, cancelledAtOnly: true);
    await pay('yesterday', 7000, at: now.subtract(const Duration(days: 1)));
    await pay('tomorrow', 7000, at: DateTime(2026, 12, 8, 0, 1));
    await prepaid('cash-prepaid', 43000, method: 'CASH');
    await prepaid('void-prepaid', 43000, cancelled: true);
    await prepaid(
      'old-prepaid',
      43000,
      at: now.subtract(const Duration(days: 1)),
    );

    expect(await transfers(), isEmpty);
  });

  test('a rental prepayment paid by transfer counts', () async {
    await prepaid('p-1', 43000, transferDate: '2026-12-06');
    await prepaid('p-2', 21500);

    final listed = await transfers();
    expect(
      listed.map(_view),
      unorderedEquals([
        ('Beto', 43000, DateTime(2026, 12, 6)),
        ('Beto', 21500, DateTime(2026, 12, 7)),
      ]),
    );
  });

  test('lists payments and prepayments together by collection time', () async {
    await pay('t-late', 1000, at: DateTime(2026, 12, 7, 17));
    await prepaid('p-mid', 2000, at: DateTime(2026, 12, 7, 12));
    await pay('t-early', 3000, customerId: 'c-2', at: DateTime(2026, 12, 7, 9));

    final listed = await transfers();
    expect(listed.map((t) => t.amount), [3000, 2000, 1000]);
  });

  test('the cash totals stay the same with transfers present', () async {
    await pay('cash', 5000, method: 'EFECTIVO');
    await pay('t-1', 9000);
    await prepaid('cash-prepaid', 43000, method: 'CASH');
    await prepaid('p-1', 21500);

    expect(await repository.watchCashCollected(now).first, 5000);
    expect(await repository.watchCashRentalPrepayments(now).first, 43000);
  });
}

(String, int, DateTime) _view(DayTransfer t) =>
    (t.customerName, t.amount, t.transferredOn);
