import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/data/repositories/customer.repository.dart';
import 'package:app/features/customers/data/repositories/drift.customer.repository.dart';
import 'package:app/features/customers/domain/usecases/disable_customer.usecase.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';

/// Disables the customer and queues it, then fails.
class _FailingAfterWriteRepository extends DriftCustomerRepository {
  _FailingAfterWriteRepository(super.db);

  @override
  Future<void> disableCustomer(String customerId) async {
    await super.disableCustomer(customerId);
    throw Exception('disk full');
  }
}

void main() {
  late AppDatabase db;
  final longAgo = DateTime(2020, 1, 1);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    for (final (id, name) in [
      ('cust-1', 'Kiosco Norte'),
      ('cust-2', 'Almacén Sur'),
    ]) {
      await db
          .into(db.customerTable)
          .insert(
            CustomerTableCompanion.insert(
              customerId: Value(id),
              name: name,
              lastModifiedDate: Value(longAgo),
            ),
          );
    }
  });
  tearDown(() => db.close());

  DisableCustomerUseCase useCase([CustomerRepository? repo]) =>
      DisableCustomerUseCase(
        customerRepository: repo ?? DriftCustomerRepository(db),
        transaction: driftTransactionRunner(db),
      );

  Future<CustomerTableData> row(String id) => (db.select(
    db.customerTable,
  )..where((t) => t.customerId.equals(id))).getSingle();

  Future<void> expectUnchanged() async {
    final customer = await row('cust-1');
    expect(customer.enabled, isTrue);
    expect(customer.lastModifiedDate, longAgo);
    expect(await db.select(db.pendingChangeTable).get(), isEmpty);
  }

  test('disables the customer, touches its modified date and queues one '
      'customer update', () async {
    await useCase().execute('cust-1');

    final customer = await row('cust-1');
    expect(customer.enabled, isFalse);
    expect(customer.lastModifiedDate.isAfter(longAgo), isTrue);
    expect((await row('cust-2')).enabled, isTrue);

    final change = await db.select(db.pendingChangeTable).getSingle();
    expect(change.entity, PendingEntity.customer.wireName);
    expect(change.entityId, 'cust-1');
    expect(change.action, PendingAction.update.wireName);
  });

  test('the disabled customer leaves the list, the search and the count '
      'right away', () async {
    final repo = DriftCustomerRepository(db);

    await useCase().execute('cust-1');

    List<String> ids(Iterable<dynamic> customers) => [
      for (final c in customers) c.id as String,
    ];
    expect(ids(await repo.getCustomersPage(page: 0, pageSize: 10)), ['cust-2']);
    expect(
      ids(await repo.searchCustomers(query: 'Kiosco', page: 0, pageSize: 10)),
      isEmpty,
    );
    expect(await repo.watchCustomerCount().first, 1);
  });

  test(
    'a missing customer throws a NotFoundFailure and queues nothing',
    () async {
      await expectLater(
        useCase().execute('ghost'),
        throwsA(isA<NotFoundFailure>()),
      );
      await expectUnchanged();
    },
  );

  group('T6 S5 a customer with pending debt cannot be disabled (L8)', () {
    Future<void> giveBalance(int balance) => db
        .into(db.customerBalanceTable)
        .insert(
          CustomerBalanceTableCompanion.insert(
            customerId: 'cust-1',
            currentBalance: Value(balance),
          ),
        );

    Future<void> pay(int amount) => DriftPaymentRepository(db).recordPayment(
      Payment(
        id: 'pay-$amount',
        customerId: 'cust-1',
        amount: amount,
        type: PaymentType.cash,
        createdAt: DateTime(2026, 12, 7, 10),
        visitId: 's-1',
      ),
    );

    Matcher debtFailure(String amount) => isA<ValidationFailure>().having(
      (f) => f.message,
      'message',
      'No se puede dar de baja: tiene una deuda pendiente de $amount. '
          'Cobrala primero.',
    );

    Future<List<PendingChangeTableData>> queuedCustomerChanges() async => [
      for (final c in await db.select(db.pendingChangeTable).get())
        if (c.entity == PendingEntity.customer.wireName) c,
    ];

    test('a debt blocks it with the amount owed, the customer stays enabled '
        'and nothing is queued', () async {
      await giveBalance(12500);

      await expectLater(
        useCase().execute('cust-1'),
        throwsA(debtFailure('\$12.500')),
      );
      await expectUnchanged();
    });

    test(
      'ensureCanDisable reports the same reason and writes nothing',
      () async {
        await giveBalance(1500);

        await expectLater(
          useCase().ensureCanDisable('cust-1'),
          throwsA(debtFailure('\$1.500')),
        );
        await expectUnchanged();
      },
    );

    test('a zero balance does not block it', () async {
      await giveBalance(0);

      await useCase().ensureCanDisable('cust-1');
      await useCase().execute('cust-1');

      expect((await row('cust-1')).enabled, isFalse);
    });

    test('a credit balance does not block it', () async {
      await giveBalance(-200);

      await useCase().ensureCanDisable('cust-1');
      await useCase().execute('cust-1');

      expect((await row('cust-1')).enabled, isFalse);
    });

    test('after paying the whole debt it is allowed', () async {
      await giveBalance(1500);
      await pay(1500);

      await useCase().execute('cust-1');

      expect((await row('cust-1')).enabled, isFalse);
      expect(await queuedCustomerChanges(), hasLength(1));
    });

    test('after a partial payment the rest still blocks it', () async {
      await giveBalance(1500);
      await pay(500);

      await expectLater(
        useCase().execute('cust-1'),
        throwsA(debtFailure('\$1.000')),
      );
      expect((await row('cust-1')).enabled, isTrue);
      expect(await queuedCustomerChanges(), isEmpty);
    });
  });

  test(
    'a failure mid-way leaves the customer enabled and the queue empty',
    () async {
      await expectLater(
        useCase(_FailingAfterWriteRepository(db)).execute('cust-1'),
        throwsA(isA<StorageFailure>()),
      );
      await expectUnchanged();
    },
  );
}
