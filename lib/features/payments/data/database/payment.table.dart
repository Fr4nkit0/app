import 'package:drift/drift.dart';
import 'package:app/core/services/database_mixins.dart';
import 'package:app/features/customers/data/database/customer.table.dart';
import 'package:app/features/visits/data/database/visit.table.dart';
import 'package:app/features/sales/data/database/sales.table.dart';

class PaymentTable extends Table with Timestamps {
  @override
  String get tableName => 'payments';

  late final paymentId = text().clientDefault(() => uuid.v4())();
  late final customerId = text().references(
    CustomerTable,
    #customerId,
    onDelete: KeyAction.restrict,
  )();

  /// Whole pesos.
  late final amount = integer()();
  late final paymentMethod =
      text()(); // 'EFECTIVO' | 'TRANSFERENCIA' | 'TARJETA' | 'CREDIT'
  late final visitId = text().nullable().references(
    VisitTable,
    #visitId,
    onDelete: KeyAction.setNull,
  )();
  late final saleId = text().nullable().references(
    SaleTable,
    #saleId,
    onDelete: KeyAction.setNull,
  )();
  late final notes = text().nullable()();
  late final status = text().withDefault(
    const Constant('CONFIRMED'),
  )(); // RecordStatus.confirmed, as a literal the generated code can copy
  late final cancelledAt = dateTime().nullable()();
  late final cancellationReason = text().nullable()();

  /// The day a transfer was made or notified, at local midnight; only a
  /// transfer carries it, null on any other payment or when unknown (S1).
  late final transferDate = dateTime().nullable()();

  /// The collection this payment is part of, shared by every payment one
  /// charge created: a sale's payments with the debt paid with it, or the
  /// two parts of a mixed debt payment (field-test-8 S7). Stored on the
  /// device only, never pushed; null for a payment stored before it
  /// existed or downloaded from the server.
  late final operationId = text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {paymentId};
}

class CustomerAccountEntryTable extends Table with Timestamps {
  @override
  String get tableName => 'customer_account_entries';

  late final customerAccountEntryId = text().clientDefault(() => uuid.v4())();
  late final customerId = text().references(
    CustomerTable,
    #customerId,
    onDelete: KeyAction.restrict,
  )();
  late final saleId = text().nullable().references(
    SaleTable,
    #saleId,
    onDelete: KeyAction.setNull,
  )();
  late final paymentId = text().nullable().references(
    PaymentTable,
    #paymentId,
    onDelete: KeyAction.setNull,
  )();
  late final createdBy = text().nullable()();
  late final entryType =
      text()(); // 'SALE' | 'PAYMENT' | 'ADJUSTMENT' | 'CREDIT_NOTE'
  /// Whole pesos.
  late final amount = integer()();
  late final direction =
      integer()(); // -1 for credit/payment, +1 for debit/sale
  late final description = text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {customerAccountEntryId};
}

class CustomerBalanceTable extends Table with Timestamps {
  @override
  String get tableName => 'customer_balances';

  late final customerId = text().references(
    CustomerTable,
    #customerId,
    onDelete: KeyAction.restrict,
  )();

  /// Whole pesos.
  late final currentBalance = integer().withDefault(const Constant(0))();
  late final lastEntryId = text().nullable().references(
    CustomerAccountEntryTable,
    #customerAccountEntryId,
    onDelete: KeyAction.setNull,
  )();

  @override
  Set<Column<Object>> get primaryKey => {customerId};
}
