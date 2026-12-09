import 'package:flutter/foundation.dart';

import 'package:app/features/payments/domain/transfer_date.dart';

/// A transfer the driver collected on the day (S3): a payment or a rental
/// prepayment paid by transfer, listed in the cash close apart from the
/// cash. Whole pesos.
@immutable
class DayTransfer {
  const DayTransfer({
    required this.customerName,
    required this.amount,
    required this.collectedAt,
    this.transferDate,
  });

  final String customerName;
  final int amount;

  /// When it was recorded on the device: the day it counts in.
  final DateTime collectedAt;

  /// The day the transfer was made, when known (S1, #15).
  final DateTime? transferDate;

  /// The day it was transferred: [transferDate], or the day it was
  /// collected when it has none.
  DateTime get transferredOn => TransferDate.dayOf(transferDate ?? collectedAt);

  @override
  bool operator ==(Object other) =>
      other is DayTransfer &&
      other.customerName == customerName &&
      other.amount == amount &&
      other.collectedAt == collectedAt &&
      other.transferDate == transferDate;

  @override
  int get hashCode =>
      Object.hash(customerName, amount, collectedAt, transferDate);

  @override
  String toString() =>
      'DayTransfer($customerName, $amount, collectedAt: $collectedAt, '
      'transferDate: $transferDate)';
}

/// The sum of [transfers], in whole pesos.
int dayTransfersTotal(Iterable<DayTransfer> transfers) =>
    transfers.fold(0, (sum, t) => sum + t.amount);
