import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/payments/data/repositories/customer_account.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/sales/data/database/record_status.dart';

/// A transfer Mercado Pago confirmed, ready to be written on the device.
class PaidLinkPaymentRecord {
  const PaidLinkPaymentRecord({
    required this.paymentId,
    required this.serverId,
    required this.customerId,
    required this.amount,
    required this.paidAt,
    this.saleId,
    this.transferDate,
    this.customerBalance,
  });

  /// New local id of the payment.
  final String paymentId;
  final int serverId;

  /// Local customer id.
  final String customerId;

  /// Whole pesos.
  final int amount;

  /// Local time the payment is registered at.
  final DateTime paidAt;

  /// Local sale id, when the link charged a sale.
  final String? saleId;

  /// The day the transfer was made, at local midnight.
  final DateTime? transferDate;

  /// The customer's balance on the server with this payment counted; null
  /// when the server did not say.
  final int? customerBalance;
}

/// Reads and writes what a Mercado Pago payment link needs on the device
/// (S7). It opens no transaction: the use case owns the unit of work
/// (ADR 0001).
abstract class PaidLinkPaymentRepository {
  /// The server id of [customerId]; null while the server does not know
  /// the customer (created on the device and not sent yet).
  Future<int?> serverCustomerId(String customerId);

  /// Whether a payment with the server id [serverId] is on the device.
  Future<bool> hasPayment(int serverId);

  /// Writes [record] as a confirmed TRANSFER payment with its ledger entry
  /// and sets the customer balance to the server's one
  /// ([PaidLinkPaymentRecord.customerBalance]) plus what is still pending
  /// on the device. Without it the balance is left as it is: the next
  /// download brings it. Nothing is queued for push: the server already
  /// holds the payment.
  Future<void> store(PaidLinkPaymentRecord record);
}

/// [PaidLinkPaymentRepository] over the app's Drift database.
class DriftPaidLinkPaymentRepository implements PaidLinkPaymentRepository {
  DriftPaidLinkPaymentRepository(this._db) : _account = CustomerAccount(_db);

  final AppDatabase _db;
  final CustomerAccount _account;

  @override
  Future<int?> serverCustomerId(String customerId) async =>
      (await (_db.select(
            _db.customerTable,
          )..where((t) => t.customerId.equals(customerId))).getSingleOrNull())
          ?.serverId;

  @override
  Future<bool> hasPayment(int serverId) async =>
      await (_db.select(_db.paymentTable)
            ..where((t) => t.serverId.equals(serverId))
            ..limit(1))
          .getSingleOrNull() !=
      null;

  @override
  Future<void> store(PaidLinkPaymentRecord record) async {
    await _db
        .into(_db.paymentTable)
        .insert(
          PaymentTableCompanion.insert(
            paymentId: Value(record.paymentId),
            customerId: record.customerId,
            amount: record.amount,
            paymentMethod: PaymentType.transfer.dbValue,
            createdAt: Value(record.paidAt),
            saleId: Value(record.saleId),
            serverId: Value(record.serverId),
            status: const Value(RecordStatus.confirmed),
            transferDate: Value(record.transferDate),
          ),
        );
    // The same ledger line a downloaded payment gets (PaymentApplier).
    final entryId = const Uuid().v4();
    await _db
        .into(_db.customerAccountEntryTable)
        .insert(
          CustomerAccountEntryTableCompanion.insert(
            customerAccountEntryId: Value(entryId),
            customerId: record.customerId,
            paymentId: Value(record.paymentId),
            entryType: 'PAYMENT',
            amount: record.amount,
            direction: -1,
            createdAt: Value(record.paidAt),
            description: const Value('Payment recorded'),
          ),
        );
    // Never subtracted here: a download that ran since the payment was
    // approved already counts it, and subtracting again would leave the
    // customer with credit they do not have. The server's balance is the
    // same whichever came first.
    final customerBalance = record.customerBalance;
    if (customerBalance != null) {
      await _account.reconcile(record.customerId, customerBalance);
    }
  }
}
