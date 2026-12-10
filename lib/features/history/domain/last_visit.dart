import 'package:flutter/foundation.dart';

import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/domain/previous_visit.dart';

/// The previous visit of a customer, for quick context before delivering
/// or collecting (S5): when it was and what the customer took, or the
/// outcome when nothing was bought.
@immutable
class LastVisit {
  const LastVisit({
    required this.date,
    this.items = const [],
    this.outcomeName,
  });

  /// When the visit was recorded, or of its first purchase when the device
  /// has no visit record (an off-route sale).
  final DateTime date;

  /// What was taken, quantities summed per product, in the order products
  /// first appear; empty when nothing was bought.
  final List<CustomerRecordItem> items;

  /// Visit outcome as the catalog names it (e.g. "Ausente"); null for an
  /// off-route sale or a visit without an outcome.
  final String? outcomeName;

  bool get bought => items.isNotEmpty;
}

/// The newest visit among [records] (a customer's records, any order),
/// leaving out [currentStopId]'s, the stop being visited now, as
/// [previousVisitOf] groups them: what its sales and rental deliveries
/// that still count took, or its outcome when nothing was bought. Null
/// when there is no previous visit.
///
/// [beforeDay] follows the same rule as VISITA ANTERIOR (S13): with it,
/// only visits of an earlier local day count, so both always name the same
/// previous visit.
LastVisit? lastVisitOf(
  Iterable<CustomerRecord> records, {
  String? currentStopId,
  DateTime? beforeDay,
}) {
  final visit = previousVisitOf(
    records,
    currentStopId: currentStopId,
    beforeDay: beforeDay,
  );
  if (visit == null) return null;
  final quantities = <String, int>{};
  for (final purchase in visit.purchases) {
    for (final item in purchase.saleItems) {
      quantities.update(
        item.productName,
        (q) => q + item.quantity,
        ifAbsent: () => item.quantity,
      );
    }
  }
  return LastVisit(
    date: visit.date,
    items: [
      for (final MapEntry(key: name, value: quantity) in quantities.entries)
        if (quantity > 0)
          CustomerRecordItem(productName: name, quantity: quantity),
    ],
    outcomeName: visit.outcomeName,
  );
}
