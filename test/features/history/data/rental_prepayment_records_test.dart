import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/history/data/repositories/history.repository.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/domain/models/history_entry_type.dart';
import 'package:app/features/history/domain/models/history_filter.dart';
import 'package:app/features/rentals/data/repositories/rental_prepayment.repository.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';

/// field-test-8 S3: a rental prepayment is traceable in the profile
/// Historial, the visit Registro and the global Historial.
void main() {
  late AppDatabase db;
  late DriftHistoryRepository sut;
  late DriftRentalPrepaymentRepository prepayments;
  final at = DateTime(2026, 12, 26, 10);

  RentalPrepayment prepayment(
    String id, {
    String? visitId = 's-1',
    int periods = 2,
    RentalPrepaymentMethod method = RentalPrepaymentMethod.cash,
    String customerId = 'cus-1',
  }) => RentalPrepayment(
    id: id,
    rentalId: 'rent-1',
    customerId: customerId,
    periods: periods,
    periodFee: 43000,
    amount: periods * 43000,
    method: method,
    recordedAt: at,
    status: RentalPrepaymentStatus.active,
    visitId: visitId,
  );

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    sut = DriftHistoryRepository(db);
    prepayments = DriftRentalPrepaymentRepository(db);
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const Value('cus-1'),
            name: 'Sanatorio',
          ),
        );
  });
  tearDown(() => db.close());

  group('profile Historial', () {
    test('a prepayment of 2 cuotas \$86.000 in cash is its own record with '
        'its amount, periods, method and visit', () async {
      await prepayments.insert(prepayment('pre-1'));

      final records = await sut.watchCustomerRecords('cus-1').first;

      final record = records.single;
      expect(record.id, 'pre-1');
      expect(record.type, CustomerRecordType.rentalPrepayment);
      expect(record.date, at);
      expect(record.amount, 86000);
      expect(record.visitId, 's-1');
      expect(record.isCancelled, isFalse);
      expect(record.rentalPrepayment?.periods, 2);
      expect(record.rentalPrepayment?.method, RentalPrepaymentMethod.cash);
      expect(record.isCancellableOn(at), isFalse);
    });

    test('a cancelled prepayment is marked cancelled', () async {
      await prepayments.insert(prepayment('pre-1'));
      await prepayments.cancel('pre-1', at: at, reason: 'Error');

      final records = await sut.watchCustomerRecords('cus-1').first;

      expect(records.single.isCancelled, isTrue);
    });

    test("another customer's prepayment is not listed", () async {
      await prepayments.insert(prepayment('pre-1', customerId: 'cus-2'));

      expect(await sut.watchCustomerRecords('cus-1').first, isEmpty);
    });

    test('a new prepayment shows up while the profile is open', () async {
      final stream = sut.watchCustomerRecords('cus-1');
      final later = expectLater(
        stream.map((r) => [for (final x in r) x.id]),
        emitsThrough(['pre-1']),
      );
      await Future<void>.delayed(Duration.zero);
      await prepayments.insert(prepayment('pre-1'));
      await later;
    });
  });

  group('visit Registro', () {
    test('the prepayments of a visit are those recorded on it only', () async {
      await prepayments.insert(prepayment('pre-1'));
      await prepayments.insert(prepayment('pre-2', visitId: 's-2'));
      await prepayments.insert(prepayment('pre-3', visitId: null));

      final found = await prepayments.watchForVisit('s-1').first;

      expect([for (final p in found) p.id], ['pre-1']);
    });
  });

  group('global Historial', () {
    test('the prepayment row names its periods and method and counts as a '
        'Cobro', () async {
      await prepayments.insert(
        prepayment('pre-1', method: RentalPrepaymentMethod.transfer),
      );

      final entry = (await sut.watchHistory().first).single;

      expect(
        entry.description,
        'Cuotas de alquiler adelantadas · 2 cuotas · Transferencia',
      );
      expect(entry.type, HistoryEntryType.payment);
      expect(entry.amount, 86000);
      expect(entry.customerName, 'Sanatorio');
    });

    test('one period reads "1 cuota"', () async {
      await prepayments.insert(prepayment('pre-1', periods: 1));

      final entry = (await sut.watchHistory().first).single;

      expect(
        entry.description,
        'Cuotas de alquiler adelantadas · 1 cuota · Efectivo',
      );
    });

    test('the Cobros filter and counter include the prepayment', () async {
      await prepayments.insert(prepayment('pre-1'));

      final cobros = await sut
          .watchHistory(
            filter: const HistoryFilter(type: HistoryEntryType.payment),
          )
          .first;
      final counts = await sut
          .watchCountsByType(since: () => DateTime(2000))
          .first;

      expect(cobros.single.description, startsWith('Cuotas de alquiler'));
      expect(counts, {HistoryEntryType.payment: 1});
    });

    test('its cancellation keeps its own label', () async {
      await prepayments.insert(prepayment('pre-1'));
      await prepayments.cancel('pre-1', at: at, reason: 'Error');

      final descriptions = [
        for (final e in await sut.watchHistory().first) e.description,
      ];

      expect(descriptions, [
        'Adelanto de alquiler anulado',
        'Cuotas de alquiler adelantadas · 2 cuotas · Efectivo',
      ]);
    });
  });
}
