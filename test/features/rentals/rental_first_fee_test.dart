import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/payments/data/repositories/customer_account.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/payments/domain/usecases/register_debt_payment.usecase.dart';
import 'package:app/features/products/data/repositories/drift.product.repository.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/domain/usecases/start_rental.usecase.dart';
import 'package:app/features/sales/data/repositories/drift.sale.repository.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/pull/balance_applier.dart';
import 'package:app/features/sync/push/customer_rental_start_pusher.dart';
import 'package:app/features/sync/push/entity_pusher.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';

import '../../support/fake_http_adapter.dart';
import '../sync/pull/pull_support.dart';

/// A payment repository whose writes fail, to prove the start is
/// all-or-nothing.
class _FailingPayments extends DriftPaymentRepository {
  _FailingPayments(super.db);

  @override
  Future<void> recordPayments(List<Payment> payments) async =>
      throw StateError('disk full');
}

/// The first rental fee paid at the start or left as debt (S6 b, S9).
void main() {
  late AppDatabase db;
  final now = DateTime(2026, 11, 28, 10, 30);
  final customer = Customer(
    id: 'c-1',
    name: 'Kiosco',
    addresses: const [],
    preferences: const [],
  );

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-1'),
            name: 'Kiosco',
            serverId: const drift.Value(10),
          ),
        );
    await db
        .into(db.containerTypeTable)
        .insert(
          ContainerTypeTableCompanion.insert(
            id: const drift.Value(5),
            code: 'FRIO_Y_CALOR',
          ),
        );
    await db
        .into(db.productTable)
        .insert(
          ProductTableCompanion.insert(
            productId: const drift.Value('rental'),
            name: 'Alquiler',
            price: 43000,
            isRental: const drift.Value(true),
            containerTypeId: const drift.Value(5),
            serverId: const drift.Value(3),
          ),
        );
  });
  tearDown(() => db.close());

  StartRentalUseCase useCase({DriftPaymentRepository? payments}) =>
      StartRentalUseCase(
        DriftRentalRepository(db),
        inventory: DriftInventoryRepository(db),
        products: DriftProductRepository(db),
        registerSale: RegisterSaleUseCase(
          saleRepo: DriftSaleRepository(db),
          paymentRepo: DriftPaymentRepository(db),
          inventoryRepo: DriftInventoryRepository(db),
          transaction: driftTransactionRunner(db),
        ),
        registerPayment: RegisterDebtPaymentUseCase(
          paymentRepo: payments ?? DriftPaymentRepository(db),
          transaction: driftTransactionRunner(db),
          now: () => now,
        ),
        transaction: driftTransactionRunner(db),
        now: () => now,
      );

  Future<void> start({
    PaymentSplit? feePayment,
    String? visitId = 'stop-1',
    DriftPaymentRepository? payments,
  }) => useCase(payments: payments).execute(
    customer: customer,
    productId: 'rental',
    dispensersDelivered: 1,
    bidones: 0,
    visitId: visitId,
    feePayment: feePayment,
  );

  Future<int> balance() => CustomerAccount(db).balanceOf('c-1');
  Future<List<PendingChange>> pending() =>
      DriftPendingChangeRepository(db).getPending();

  Future<void> agreement(int price, {String? validTo}) => db
      .into(db.customerAgreementTable)
      .insert(
        CustomerAgreementTableCompanion.insert(
          customerId: 'c-1',
          productId: 'rental',
          unitPrice: price,
          validFrom: '2026-11-01',
          validTo: drift.Value(validTo),
          serverId: const drift.Value(7),
        ),
      );

  Future<void> pull(int serverBalance) async => BalanceApplier(db).applyChanges(
    {
      'customer_balances': [
        {'id': 400, 'customer_id': 10, 'current_balance': '$serverBalance.00'},
      ],
    },
    await pullContext(db),
  );

  Future<void> answerStart(String status, {int? serverId}) async {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = FakeHttpAdapter((options) {
        final body = Map<String, dynamic>.from(options.data as Map);
        final record = (body['customer_rental_starts'] as List).single as Map;
        return FakeHttpAdapter.json(200, {
          'data': {
            'customer_rental_starts': [
              {
                'uuid': record['uuid'],
                'status': status,
                'server_id': serverId,
                if (status == 'rejected')
                  'error': 'El alta tiene más de 3 días.',
              },
            ],
          },
        });
      });
    await SyncEngine(
      dio: dio,
      db: db,
      sync: SyncService(dio, db),
      pushers: <EntityPusher>[CustomerRentalStartPusher(db)],
    ).push();
  }

  group('the first fee', () {
    test('is the list price without an agreement', () async {
      expect(await useCase().firstFee('c-1', 'rental'), 43000);
    });

    test('is the price of the agreement in force today', () async {
      await agreement(40000);
      expect(await useCase().firstFee('c-1', 'rental'), 40000);
    });

    test('ignores an agreement no longer in force', () async {
      await agreement(40000, validTo: '2026-11-20');
      expect(await useCase().firstFee('c-1', 'rental'), 43000);
    });

    test('is unresolved for a product without a price', () async {
      await (db.update(db.productTable)
            ..where((t) => t.productId.equals('rental')))
          .write(const ProductTableCompanion(price: drift.Value(0)));
      expect(await useCase().firstFee('c-1', 'rental'), isNull);
    });
  });

  group('paid now', () {
    test('in cash: one debt payment of the fee linked to the visit, the '
        'balance is 0', () async {
      await start(feePayment: const PaymentSplit(cash: 43000));

      final payment = await db.select(db.paymentTable).getSingle();
      expect(payment.customerId, 'c-1');
      expect(payment.amount, 43000);
      expect(payment.paymentMethod, PaymentType.cash.dbValue);
      expect(payment.visitId, 'stop-1');
      expect(payment.saleId, isNull);
      expect(await balance(), 0);
      final rental = await db.select(db.customerRentalTable).getSingle();
      expect(rental.fee, 43000);
      final entities = [for (final c in await pending()) c.entity];
      expect(entities.first, PendingEntity.customerRentalStart);
      expect(entities.where((e) => e == PendingEntity.payment), hasLength(1));
    });

    test('mixed: a cash and a transfer payment adding up to the fee', () async {
      await start(feePayment: const PaymentSplit(cash: 20000, transfer: 23000));

      final payments = await db.select(db.paymentTable).get();
      expect(
        {for (final p in payments) p.paymentMethod: p.amount},
        {'EFECTIVO': 20000, 'TRANSFERENCIA': 23000},
      );
      expect(payments.every((p) => p.visitId == 'stop-1'), isTrue);
      expect(await balance(), 0);
    });

    test('at the agreement price when one is in force', () async {
      await agreement(40000);
      await start(feePayment: const PaymentSplit(transfer: 40000));

      expect((await db.select(db.paymentTable).getSingle()).amount, 40000);
      expect(await balance(), 0);
    });

    test('a partial payment (S4) records the amount paid; the rest stays '
        'as debt', () async {
      await start(feePayment: const PaymentSplit(cash: 40000));

      final payment = await db.select(db.paymentTable).getSingle();
      expect(payment.amount, 40000);
      expect(payment.paymentMethod, PaymentType.cash.dbValue);
      expect(payment.visitId, 'stop-1');
      expect((await db.select(db.customerRentalTable).getSingle()).fee, 43000);
      expect(await balance(), 3000);
      final entities = [for (final c in await pending()) c.entity];
      expect(entities.first, PendingEntity.customerRentalStart);
      expect(entities.where((e) => e == PendingEntity.payment), hasLength(1));
    });

    test('a mixed partial payment records both parts; the rest stays as '
        'debt', () async {
      await start(feePayment: const PaymentSplit(cash: 25000, transfer: 15000));

      final payments = await db.select(db.paymentTable).get();
      expect(
        {for (final p in payments) p.paymentMethod: p.amount},
        {'EFECTIVO': 25000, 'TRANSFERENCIA': 15000},
      );
      expect(await balance(), 3000);
    });

    for (final split in const [
      PaymentSplit(cash: 43001),
      PaymentSplit(cash: 43000, transfer: 1),
      PaymentSplit(cash: -1, transfer: 43001),
      PaymentSplit.none,
    ]) {
      test('a payment of 0, over the fee or with a negative part ($split) '
          'is refused and writes nothing', () async {
        await expectLater(
          start(feePayment: split),
          throwsA(
            isA<ValidationFailure>().having(
              (f) => f.message,
              'message',
              StartRentalUseCase.feePaymentOutOfRange(43000),
            ),
          ),
        );
        expect(await db.select(db.customerRentalTable).get(), isEmpty);
        expect(await db.select(db.paymentTable).get(), isEmpty);
        expect(await db.select(db.containerMovementTable).get(), isEmpty);
        expect(await balance(), 0);
        expect(await pending(), isEmpty);
      });
    }

    test('without a resolved fee paying now is refused', () async {
      await (db.update(db.productTable)
            ..where((t) => t.productId.equals('rental')))
          .write(const ProductTableCompanion(price: drift.Value(0)));
      await expectLater(
        start(feePayment: const PaymentSplit(cash: 43000)),
        throwsA(
          isA<ValidationFailure>().having(
            (f) => f.message,
            'message',
            StartRentalUseCase.feeUnresolved,
          ),
        ),
      );
      expect(await db.select(db.customerRentalTable).get(), isEmpty);
      expect(await pending(), isEmpty);
    });

    test('a failing payment rolls the whole start back', () async {
      await expectLater(
        start(
          feePayment: const PaymentSplit(cash: 43000),
          payments: _FailingPayments(db),
        ),
        throwsA(isA<StorageFailure>()),
      );
      expect(await db.select(db.customerRentalTable).get(), isEmpty);
      expect(await db.select(db.containerMovementTable).get(), isEmpty);
      expect(await db.select(db.paymentTable).get(), isEmpty);
      expect(await balance(), 0);
      expect(await pending(), isEmpty);
    });
  });

  group('left as debt', () {
    test('the balance owes the fee and no payment is recorded', () async {
      await start();

      expect(await db.select(db.paymentTable).get(), isEmpty);
      expect(await balance(), 43000);
      expect((await db.select(db.customerRentalTable).getSingle()).fee, 43000);
    });

    test('without a resolved fee nothing is charged locally', () async {
      await (db.update(db.productTable)
            ..where((t) => t.productId.equals('rental')))
          .write(const ProductTableCompanion(price: drift.Value(0)));
      await start();

      expect(await balance(), 0);
      expect((await db.select(db.customerRentalTable).getSingle()).fee, isNull);
    });
  });

  group('the account through sync (ADR 0003)', () {
    test('a pull before the start is sent keeps the fee owed', () async {
      await start();
      await pull(0);
      expect(await balance(), 43000);
    });

    test('paid now, a pull before anything is sent keeps 0', () async {
      await start(feePayment: const PaymentSplit(cash: 43000));
      await pull(0);
      expect(await balance(), 0);
    });

    test('accepted, the server balance carries the fee once', () async {
      await start();
      await answerStart('accepted', serverId: 80);
      expect(await balance(), 43000);

      await pull(43000);
      expect(await balance(), 43000);
    });

    test('rejected, the local fee charge is taken back', () async {
      await start();
      await answerStart('rejected');

      expect(await db.select(db.customerRentalTable).get(), isEmpty);
      expect(await balance(), 0);
      await pull(0);
      expect(await balance(), 0);
    });

    test('rejected after paying now, the payment stays: the customer holds '
        'it in favor', () async {
      await start(feePayment: const PaymentSplit(cash: 43000));
      await answerStart('rejected');

      expect(await db.select(db.paymentTable).get(), hasLength(1));
      expect(await balance(), -43000);
    });
  });
}
