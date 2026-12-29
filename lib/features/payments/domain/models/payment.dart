import 'package:flutter/foundation.dart';

import 'package:app/features/sales/domain/same_day.dart';

enum PaymentType {
  cash,
  transfer,
  credit;

  String get dbValue {
    switch (this) {
      case PaymentType.cash:
        return 'EFECTIVO';
      case PaymentType.transfer:
        return 'TRANSFERENCIA';
      case PaymentType.credit:
        return 'CREDIT';
    }
  }

  static PaymentType fromDb(String value) {
    switch (value) {
      case 'TRANSFERENCIA':
        return PaymentType.transfer;
      case 'CREDIT':
        return PaymentType.credit;
      default:
        return PaymentType.cash;
    }
  }
}

@immutable
class Payment {
  const Payment({
    required this.id,
    required this.customerId,
    required this.amount,
    required this.type,
    required this.createdAt,
    this.visitId,
    this.saleId,
    this.notes,
    this.isCancelled = false,
    this.transactionUuid,
    this.transferDate,
    this.operationId,
  });

  final String id;
  final String customerId;
  final int amount;
  final PaymentType type;
  final DateTime createdAt;
  final String? visitId;
  final String? saleId;
  final String? notes;

  /// A cancelled payment stays listed but no longer counts.
  final bool isCancelled;

  /// The money movement this payment is part of, shared with the other
  /// payments of the same method in one operation (a sale paid together
  /// with previous debt); null for a payment on its own. It travels only in
  /// the queued change, so a payment read back from storage has none.
  final String? transactionUuid;

  /// The day the transfer was made or notified, at local midnight (S1, #15);
  /// only a [PaymentType.transfer] payment carries it and the repository
  /// stores it for no other. Null when it was not recorded.
  final DateTime? transferDate;

  /// The collection this payment is part of, shared by every payment one
  /// charge created (a sale's payments and the debt paid with it, or the
  /// parts of a mixed debt payment), so a record lists them as one
  /// operation (field-test-8 S7). Unlike [transactionUuid] it is stored on
  /// the device and never pushed; null for a payment of its own, stored
  /// before it existed or downloaded from the server.
  final String? operationId;

  /// This payment as part of the collection [operationId].
  Payment withOperationId(String operationId) => Payment(
    id: id,
    customerId: customerId,
    amount: amount,
    type: type,
    createdAt: createdAt,
    visitId: visitId,
    saleId: saleId,
    notes: notes,
    isCancelled: isCancelled,
    transactionUuid: transactionUuid,
    transferDate: transferDate,
    operationId: operationId,
  );

  /// Only a confirmed payment of [now]'s day that did not settle a sale can
  /// be cancelled on its own; a sale's payments go with the sale.
  bool isCancellableOn(DateTime now) =>
      !isCancelled && saleId == null && isSameDay(createdAt, now);
}
