import 'package:flutter/foundation.dart';

import 'package:app/features/history/domain/models/customer_record.dart';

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
/// leaving out [currentStopId]'s, the stop being visited now.
///
/// Records are grouped by visit: a visit record with the sales and rental
/// deliveries linked to it (by its stop or, for older records, by the visit
/// itself). An off-route sale or rental delivery is a visit of its own.
/// Only the sales and rental deliveries that still count (not cancelled,
/// not rejected) are purchases; a group with neither a visit record nor a
/// purchase is not a visit. Payments and container movements never make a
/// visit. Null when there is no previous visit.
LastVisit? lastVisitOf(
  Iterable<CustomerRecord> records, {
  String? currentStopId,
}) {
  final stopOfVisit = {
    for (final r in records)
      if (r.type == CustomerRecordType.visit && r.stopId != null)
        r.id: r.stopId!,
  };
  final groups = <String, _VisitGroup>{};
  for (final record in records) {
    final key = switch (record.type) {
      CustomerRecordType.visit => record.stopId ?? record.id,
      CustomerRecordType.sale ||
      CustomerRecordType.rentalDelivery => switch (record.visitId) {
        final visitId? => stopOfVisit[visitId] ?? visitId,
        null => 'off-route:${record.id}',
      },
      CustomerRecordType.payment ||
      CustomerRecordType.containerMovement => null,
    };
    if (key == null || key == currentStopId) continue;
    final group = groups.putIfAbsent(key, _VisitGroup.new);
    if (record.type == CustomerRecordType.visit) {
      final visit = group.visit;
      if (visit == null || record.date.isAfter(visit.date)) {
        group.visit = record;
      }
    } else if (!record.isCancelled && !record.isRejected) {
      group.purchases.add(record);
    }
  }

  LastVisit? newest;
  for (final group in groups.values) {
    final candidate = group.toLastVisit();
    if (candidate == null) continue;
    if (newest == null || candidate.date.isAfter(newest.date)) {
      newest = candidate;
    }
  }
  return newest;
}

class _VisitGroup {
  CustomerRecord? visit;
  final purchases = <CustomerRecord>[];

  LastVisit? toLastVisit() {
    final visit = this.visit;
    if (visit == null && purchases.isEmpty) return null;
    purchases.sort((a, b) => a.date.compareTo(b.date));
    final quantities = <String, int>{};
    for (final purchase in purchases) {
      for (final item in purchase.saleItems) {
        quantities.update(
          item.productName,
          (q) => q + item.quantity,
          ifAbsent: () => item.quantity,
        );
      }
    }
    return LastVisit(
      date: visit?.date ?? purchases.first.date,
      items: [
        for (final MapEntry(key: name, value: quantity) in quantities.entries)
          if (quantity > 0)
            CustomerRecordItem(productName: name, quantity: quantity),
      ],
      outcomeName: visit?.outcomeName,
    );
  }
}
