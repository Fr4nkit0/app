import 'package:flutter/foundation.dart';

import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/domain/transfer_date.dart';

/// How an amount is paid: a cash part and a transfer part.
@immutable
class PaymentSplit {
  const PaymentSplit({this.cash = 0, this.transfer = 0, this.transferDate});

  static const none = PaymentSplit();

  /// Delay of a transfer after the cash of the same split, so cash is listed first.
  static const transferAfterCash = Duration(milliseconds: 10);

  final int cash;
  final int transfer;

  /// The day the [transfer] part was made or notified (S1, #15); only its
  /// transfer payment carries it, never the cash one. Null when not
  /// recorded.
  final DateTime? transferDate;

  int get total => cash + transfer;

  /// The payments of this split: cash first, then transfer; a part of 0
  /// produces no payment; the transfer one carries the [transferDate]'s
  /// day. [idFor] receives the payment's position in the
  /// returned list. [transactionUuidFor], when given, sets the transaction
  /// uuid of each payment by its type.
  List<Payment> toPayments({
    required String customerId,
    required DateTime at,
    required String Function(int index) idFor,
    String? visitId,
    String? saleId,
    String Function(PaymentType type)? transactionUuidFor,
  }) {
    final payments = <Payment>[];
    void add(PaymentType type, int amount, DateTime createdAt) => payments.add(
      Payment(
        id: idFor(payments.length),
        customerId: customerId,
        amount: amount,
        type: type,
        createdAt: createdAt,
        visitId: visitId,
        saleId: saleId,
        transactionUuid: transactionUuidFor?.call(type),
        transferDate: type == PaymentType.transfer && transferDate != null
            ? TransferDate.dayOf(transferDate!)
            : null,
      ),
    );

    if (cash > 0) add(PaymentType.cash, cash, at);
    if (transfer > 0) {
      add(
        PaymentType.transfer,
        transfer,
        payments.isEmpty ? at : at.add(transferAfterCash),
      );
    }
    return payments;
  }

  @override
  bool operator ==(Object other) =>
      other is PaymentSplit &&
      other.cash == cash &&
      other.transfer == transfer &&
      other.transferDate == transferDate;

  @override
  int get hashCode => Object.hash(cash, transfer, transferDate);

  @override
  String toString() =>
      'PaymentSplit(cash: $cash, transfer: $transfer'
      '${transferDate == null ? '' : ', transferDate: $transferDate'})';
}
