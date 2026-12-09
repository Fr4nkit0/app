import 'package:drift/drift.dart' show OrderingTerm;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/sales/data/repositories/drift.sale.repository.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';

/// S1 (#15): a sale paid by transfer keeps the day of the transfer on its
/// transfer payments only.
void main() {
  late AppDatabase db;
  late RegisterSaleUseCase sut;
  final soldAt = DateTime(2026, 12, 4, 11);

  const water = Product(id: 'p-1', name: 'Agua', unitLabel: '', price: 1000);
  final customer = Customer(
    id: 'c-1',
    name: 'Ana',
    addresses: const [],
    preferences: const [],
  );

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    sut = RegisterSaleUseCase(
      saleRepo: DriftSaleRepository(db),
      paymentRepo: DriftPaymentRepository(db),
      inventoryRepo: DriftInventoryRepository(db),
      transaction: driftTransactionRunner(db),
    );
  });
  tearDown(() => db.close());

  Sale sale({
    PaymentMethod method = PaymentMethod.mixed,
    int? cash,
    int? transfer,
    DateTime? transferDate,
  }) => Sale(
    id: 'sale-1',
    customer: customer,
    items: const [SaleItem(product: water, quantity: 2)],
    total: 2000,
    paymentMethod: method,
    date: soldAt,
    cashAmount: cash,
    transferAmount: transfer,
    transferDate: transferDate,
  );

  Future<List<(String, int, DateTime?)>> stored() async => [
    for (final r in await (db.select(
      db.paymentTable,
    )..orderBy([(t) => OrderingTerm.asc(t.createdAt)])).get())
      (r.paymentMethod, r.amount, r.transferDate),
  ];

  test('a mixed sale dates its transfer payment only', () async {
    await sut.execute(
      sale(cash: 800, transfer: 1200, transferDate: DateTime(2026, 12, 2)),
    );

    expect(await stored(), [
      ('EFECTIVO', 800, null),
      ('TRANSFERENCIA', 1200, DateTime(2026, 12, 2)),
    ]);
  });

  test('a transfer sale that also pays debt dates both transfers', () async {
    await sut.execute(
      sale(method: PaymentMethod.transfer, transferDate: DateTime(2026, 12, 2)),
      debtAmount: 500,
    );

    expect(await stored(), [
      ('TRANSFERENCIA', 2000, DateTime(2026, 12, 2)),
      ('TRANSFERENCIA', 500, DateTime(2026, 12, 2)),
    ]);
  });

  test('a cash sale stores no transfer date', () async {
    await sut.execute(
      sale(method: PaymentMethod.cash, transferDate: DateTime(2026, 12, 2)),
    );

    expect(await stored(), [('EFECTIVO', 2000, null)]);
  });

  test('a sale without a transfer date stores none, as before', () async {
    await sut.execute(sale(method: PaymentMethod.transfer));

    expect(await stored(), [('TRANSFERENCIA', 2000, null)]);
  });

  test('a transfer date after the sale is rejected and nothing is '
      'recorded', () async {
    await expectLater(
      sut.execute(
        sale(
          method: PaymentMethod.transfer,
          transferDate: DateTime(2026, 12, 5),
        ),
      ),
      throwsA(
        isA<ValidationFailure>().having(
          (f) => f.message,
          'message',
          'La fecha de la transferencia no puede ser posterior al pago.',
        ),
      ),
    );
    expect(await db.select(db.saleTable).get(), isEmpty);
    expect(await db.select(db.paymentTable).get(), isEmpty);
    expect(await db.select(db.pendingChangeTable).get(), isEmpty);
  });

  test(
    'a transfer date more than 30 days before the sale is rejected',
    () async {
      await expectLater(
        sut.execute(
          sale(
            method: PaymentMethod.transfer,
            transferDate: DateTime(2026, 11, 3),
          ),
        ),
        throwsA(isA<ValidationFailure>()),
      );
      expect(await db.select(db.saleTable).get(), isEmpty);
      expect(await db.select(db.paymentTable).get(), isEmpty);
    },
  );
}
