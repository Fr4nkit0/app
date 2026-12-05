import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/history/data/repositories/history.repository.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';

/// S1 (#15): a transfer made on another day than its registration says so.
void main() {
  late AppDatabase db;
  late DriftHistoryRepository sut;
  final registeredAt = DateTime(2026, 12, 4, 11);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    sut = DriftHistoryRepository(db);
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const Value('cus-1'),
            name: 'Ana Gómez',
          ),
        );
  });
  tearDown(() => db.close());

  Future<void> insertTransfer(
    String id, {
    DateTime? transferDate,
    String? notes,
  }) async {
    await db
        .into(db.paymentTable)
        .insert(
          PaymentTableCompanion.insert(
            paymentId: Value(id),
            customerId: 'cus-1',
            amount: 1200,
            paymentMethod: 'TRANSFERENCIA',
            createdAt: Value(registeredAt),
            transferDate: Value(transferDate),
            notes: Value(notes),
          ),
        );
    await DriftPendingChangeRepository(db).enqueue(
      entity: PendingEntity.payment,
      entityId: id,
      action: PendingAction.insert,
    );
  }

  test('the history describes a transfer of an earlier day', () async {
    await insertTransfer('pay-1', transferDate: DateTime(2026, 12, 2));
    await insertTransfer(
      'pay-2',
      transferDate: DateTime(2026, 12, 1),
      notes: 'Comprobante por WhatsApp',
    );
    await insertTransfer('pay-3', transferDate: DateTime(2026, 12, 4));

    final entries = await sut.watchHistory().first;
    final descriptions = {for (final e in entries) e.id: e.description};

    expect(
      descriptions.values,
      containsAll(<String>[
        'Transferido el 02/12',
        'Comprobante por WhatsApp · Transferido el 01/12',
      ]),
    );
    // Same day as registered: described as before.
    expect(
      descriptions.values.where((d) => d.contains('Transferido')),
      hasLength(2),
    );
  });

  test('a customer record of a transfer carries its transfer date', () async {
    await insertTransfer('pay-1', transferDate: DateTime(2026, 12, 2));

    final records = await sut.watchCustomerRecords('cus-1').first;
    final payment = records.singleWhere(
      (r) => r.type == CustomerRecordType.payment,
    );
    expect(payment.transferDate, DateTime(2026, 12, 2));
  });
}
