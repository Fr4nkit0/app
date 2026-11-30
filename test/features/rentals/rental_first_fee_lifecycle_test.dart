import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/payments/data/repositories/customer_account.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/payments/domain/usecases/register_debt_payment.usecase.dart';
import 'package:app/features/products/data/repositories/drift.product.repository.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/domain/usecases/start_rental.usecase.dart';
import 'package:app/features/sales/data/repositories/drift.sale.repository.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';
import 'package:app/features/sync/pull/balance_applier.dart';
import 'package:app/features/sync/pull/customer_rental_applier.dart';
import 'package:app/features/sync/push/customer_rental_start_pusher.dart';
import 'package:app/features/sync/push/entity_pusher.dart';
import 'package:app/features/sync/push/payment_pusher.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';

import '../../support/fake_http_adapter.dart';
import '../sync/pull/pull_support.dart';

/// Probe: first fee (S6b/S9) through the whole sync lifecycle, ADR 0003.
void main() {
  late AppDatabase db;
  final now = DateTime(2026, 11, 28, 10, 30);
  const b0 = 5000; // prior debt
  const fee = 43000;
  final customer = Customer(
    id: 'c-1',
    name: 'Kiosco',
    addresses: const [],
    preferences: const [],
  );
  late List<Map<String, dynamic>> sentBodies;

  setUp(() async {
    sentBodies = [];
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
            price: fee,
            isRental: const drift.Value(true),
            containerTypeId: const drift.Value(5),
            serverId: const drift.Value(3),
          ),
        );
    for (final (id, code) in [(1, 'CASH'), (2, 'TRANSFER')]) {
      await db
          .into(db.paymentMethodTable)
          .insert(
            PaymentMethodTableCompanion.insert(
              id: drift.Value(id),
              code: code,
              name: code,
            ),
          );
    }
    await CustomerAccount(db).post('c-1', b0);
    // Already holds a dispenser: the start delivers none (S12 a).
    await db
        .into(db.customerContainerBalanceTable)
        .insert(
          CustomerContainerBalanceTableCompanion.insert(
            customerId: 'c-1',
            containerType: 'FRIO_Y_CALOR',
            quantity: const drift.Value(1),
          ),
        );
  });
  tearDown(() => db.close());

  StartRentalUseCase useCase() => StartRentalUseCase(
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
      paymentRepo: DriftPaymentRepository(db),
      transaction: driftTransactionRunner(db),
      now: () => now,
    ),
    transaction: driftTransactionRunner(db),
    now: () => now,
  );

  Future<void> start({PaymentSplit? pay}) => useCase().execute(
    customer: customer,
    productId: 'rental',
    dispenserDelivered: false,
    bidones: 0,
    visitId: 'stop-1',
    feePayment: pay,
  );

  Future<int> balance() => CustomerAccount(db).balanceOf('c-1');
  Future<int> delta() => CustomerAccount(db).pendingDelta('c-1');

  Future<void> pull(int serverBalance) async => BalanceApplier(db).applyChanges(
    {
      'customer_balances': [
        {'id': 400, 'customer_id': 10, 'current_balance': '$serverBalance.00'},
      ],
    },
    await pullContext(db),
  );

  /// One push of starts and payments; [start] / [payment] are the status
  /// answered ('accepted', 'rejected', or null = no answer).
  Future<void> push({String? start, String? payment}) async {
    var nextId = 900;
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = FakeHttpAdapter((options) {
        final body = Map<String, dynamic>.from(options.data as Map);
        sentBodies.add(body);
        List<Map<String, dynamic>> answer(String key, String? status) => [
          if (status != null)
            for (final r in (body[key] as List? ?? const []))
              {
                'uuid': (r as Map)['uuid'],
                'status': status,
                'server_id': status == 'accepted' ? nextId++ : null,
                'review_reasons': const [],
                if (status == 'rejected') 'error': 'no',
              },
        ];
        return FakeHttpAdapter.json(200, {
          'data': {
            'customer_rental_starts': answer('customer_rental_starts', start),
            'payments': answer('payments', payment),
          },
        });
      });
    await SyncEngine(
      dio: dio,
      db: db,
      sync: SyncService(dio, db),
      pushers: <EntityPusher>[
        CustomerRentalStartPusher(db, today: () => now),
        PaymentPusher(db, today: () => now),
      ],
    ).push();
  }

  for (final pay in const [
    PaymentSplit(cash: fee),
    PaymentSplit(transfer: fee),
    PaymentSplit(cash: 20000, transfer: 23000),
  ]) {
    group('paid now $pay', () {
      test(
        'local 0 delta, one start + payment(s) with no sale and the '
        'visit; pull-before-push, push accepted, pull with fee+payment',
        () async {
          await start(pay: pay);
          expect(await balance(), b0);
          expect(await delta(), 0);
          final payments = await db.select(db.paymentTable).get();
          expect(payments.fold<int>(0, (s, p) => s + p.amount), fee);
          expect(payments.every((p) => p.saleId == null), isTrue);
          expect(payments.every((p) => p.visitId == 'stop-1'), isTrue);

          await pull(b0);
          expect(await balance(), b0, reason: 'pull before push');

          await push(start: 'accepted', payment: 'accepted');
          expect(await balance(), b0, reason: 'after push accepted');
          expect(await delta(), 0);
          final body = sentBodies.single;
          expect((body['customer_rental_starts'] as List), hasLength(1));
          expect((body['payments'] as List), hasLength(payments.length));
          for (final p in body['payments'] as List) {
            expect((p as Map).containsKey('sale_uuid'), isFalse);
            expect(p.containsKey('sale_id'), isFalse);
          }

          await pull(b0 + fee - fee);
          expect(await balance(), b0, reason: 'pull with fee and payment');
        },
      );
    });
  }

  test(
    'debt: +fee locally; pull before push; push accepted; pull with fee',
    () async {
      await start();
      expect(await balance(), b0 + fee);
      expect(await delta(), fee);
      expect(await db.select(db.paymentTable).get(), isEmpty);
      await pull(b0);
      expect(await balance(), b0 + fee);
      await push(start: 'accepted');
      expect(await delta(), 0);
      expect(await balance(), b0 + fee);
      await pull(b0 + fee);
      expect(await balance(), b0 + fee);
      expect(sentBodies.single.containsKey('payments'), isFalse);
    },
  );

  test('start accepted, payment unanswered: pull with only the fee keeps '
      'the payment pending once', () async {
    await start(pay: const PaymentSplit(cash: fee));
    await push(start: 'accepted');
    expect(await delta(), -fee);
    expect(await balance(), b0);
    await pull(b0 + fee);
    expect(await balance(), b0);
    await push(payment: 'accepted');
    await pull(b0);
    expect(await balance(), b0);
  });

  test(
    'start rejected, payment accepted: -fee locally, matching the server',
    () async {
      await start(pay: const PaymentSplit(cash: fee));
      await push(start: 'rejected', payment: 'accepted');
      expect(await balance(), b0 - fee);
      expect(await delta(), 0);
      await pull(b0 - fee);
      expect(await balance(), b0 - fee);
    },
  );

  test('start rejected, payment unanswered then accepted', () async {
    await start(pay: const PaymentSplit(cash: fee));
    await push(start: 'rejected');
    expect(await balance(), b0 - fee);
    expect(await delta(), -fee);
    await pull(b0); // server has nothing
    expect(await balance(), b0 - fee);
    await push(payment: 'accepted');
    await pull(b0 - fee);
    expect(await balance(), b0 - fee);
  });

  test('start accepted, payment rejected: owes the fee', () async {
    await start(pay: const PaymentSplit(cash: fee));
    await push(start: 'accepted', payment: 'rejected');
    expect(await balance(), b0 + fee);
    await pull(b0 + fee);
    expect(await balance(), b0 + fee);
  });

  test('both rejected: back to the prior balance', () async {
    await start(pay: const PaymentSplit(cash: fee));
    await push(start: 'rejected', payment: 'rejected');
    expect(await balance(), b0);
    await pull(b0);
    expect(await balance(), b0);
  });

  test('debt, start rejected: back to the prior balance', () async {
    await start();
    await push(start: 'rejected');
    expect(await balance(), b0);
    await pull(b0);
    expect(await balance(), b0);
  });

  test(
    'bootstrap reconcileCustomer before push (paid mixed) keeps b0',
    () async {
      await start(pay: const PaymentSplit(cash: 1000, transfer: 42000));
      await BalanceApplier(db).reconcileCustomer('c-1', {
        'balance': {'current_balance': '$b0.00'},
      });
      expect(await balance(), b0);
    },
  );

  test('a customer_rentals bootstrap while the start is pending keeps the '
      'local rental and its fee in the delta', () async {
    await start();
    await CustomerRentalApplier(
      db,
    ).replaceForCustomer('c-1', const [], await pullContext(db));
    expect(await db.select(db.customerRentalTable).get(), hasLength(1));
    expect(await delta(), fee);
    await pull(b0);
    expect(await balance(), b0 + fee);
  });

  test('accepted then the server rental (different fee) is pulled: the '
      'balance follows the server only', () async {
    await start();
    await push(start: 'accepted');
    final serverId =
        (await db.select(db.customerRentalTable).getSingle()).serverId;
    await CustomerRentalApplier(db).applyChanges({
      'customer_rentals': [
        {
          'id': serverId,
          'customer_id': 10,
          'product_id': 3,
          'started_on': '2026-11-28',
          'next_charge_on': '2026-12-28',
          'fee': '45000.00',
          'enabled': true,
        },
      ],
    }, await pullContext(db));
    expect(await delta(), 0);
    await pull(b0 + fee);
    expect(await balance(), b0 + fee);
  });
}
