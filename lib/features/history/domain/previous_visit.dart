import 'package:flutter/foundation.dart';

import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/domain/models/reschedule_target.dart';

/// A previous visit of a customer with what was recorded at it (S6): its
/// sales, payments, container returns, rental deliveries and rental
/// prepayments (field-test-8 S3), read-only.
@immutable
class PreviousVisit {
  const PreviousVisit({
    required this.date,
    this.stopId,
    this.outcomeName,
    this.outcomeCode,
    this.outcomeTriggersReschedule = false,
    this.rescheduledTo,
    this.observations,
    this.sales = const [],
    this.payments = const [],
    this.returns = const [],
    this.rentalDeliveries = const [],
    this.rentalPrepayments = const [],
  });

  /// When the visit was recorded, or of its first purchase when the device
  /// has no visit record (an off-route sale).
  final DateTime date;

  /// The route stop it was recorded at; null for an off-route sale.
  final String? stopId;

  /// Visit outcome as the catalog names it (e.g. "Ausente"); null for an
  /// off-route sale or a visit without an outcome.
  final String? outcomeName;

  /// Server code of the outcome (e.g. "absent").
  final String? outcomeCode;
  final bool outcomeTriggersReschedule;

  /// Where the visit was moved to when it was rescheduled and the device
  /// knows it (field-test-7 S2).
  final RescheduleTarget? rescheduledTo;
  final String? observations;

  /// Every record of each kind, oldest first, cancelled ones too.
  final List<CustomerRecord> sales;
  final List<CustomerRecord> payments;

  /// Container movements that returned containers.
  final List<CustomerRecord> returns;
  final List<CustomerRecord> rentalDeliveries;

  /// Rental prepayments recorded on the visit (field-test-8 S3).
  final List<CustomerRecord> rentalPrepayments;

  /// The sales and rental deliveries that still count (not cancelled, not
  /// rejected), oldest first.
  List<CustomerRecord> get purchases =>
      [...sales, ...rentalDeliveries].where(_counts).toList()
        ..sort((a, b) => a.date.compareTo(b.date));

  /// Whether a sale that still counts was made at it.
  bool get hasSales => sales.any(_counts);

  static bool _counts(CustomerRecord r) => !r.isCancelled && !r.isRejected;
}

/// Every visit among [records] (a customer's records, any order), newest
/// first, leaving out [excludeStopId]'s (the stop being visited now), each
/// with the records made at it (S13).
///
/// Records are grouped by visit: a visit record with the sales, rental
/// deliveries, payments and container movements linked to it, by its stop
/// or, for records the server sent, by the visit itself. A payment or
/// movement linked only to a sale goes with that sale. A rental prepayment
/// goes with the visit it was recorded on; an off-route one with none. An
/// off-route sale or rental delivery is a visit of its own. A group with
/// neither a visit record nor a purchase that still counts is not a visit,
/// so payments, movements and prepayments never make one.
List<PreviousVisit> visitsOf(
  Iterable<CustomerRecord> records, {
  String? excludeStopId,
}) {
  final stopOfVisit = {
    for (final r in records)
      if (r.type == CustomerRecordType.visit && r.stopId != null)
        r.id: r.stopId!,
  };
  String linked(String visitId) => stopOfVisit[visitId] ?? visitId;
  String ownOrOffRoute(CustomerRecord r) => switch (r.visitId) {
    final visitId? => linked(visitId),
    null => 'off-route:${r.id}',
  };
  final keyOfSale = {
    for (final r in records)
      if (r.type == CustomerRecordType.sale) r.id: ownOrOffRoute(r),
  };

  final groups = <String, _VisitGroup>{};
  for (final record in records) {
    final key = switch (record.type) {
      CustomerRecordType.visit => record.stopId ?? record.id,
      CustomerRecordType.sale ||
      CustomerRecordType.rentalDelivery => ownOrOffRoute(record),
      CustomerRecordType.payment ||
      CustomerRecordType.containerMovement => switch (record) {
        CustomerRecord(visitId: final visitId?) => linked(visitId),
        CustomerRecord(saleId: final saleId?) => keyOfSale[saleId],
        _ => null,
      },
      CustomerRecordType.rentalPrepayment => switch (record.visitId) {
        final visitId? => linked(visitId),
        null => null,
      },
      // A correction is not something the customer took or paid.
      CustomerRecordType.balanceCorrection => null,
    };
    if (key == null || key == excludeStopId) continue;
    groups.putIfAbsent(key, _VisitGroup.new).add(record);
  }

  final visits = [for (final group in groups.values) ?group.toPreviousVisit()];
  // Stable: visits at the same instant keep the order they were met in.
  return _newestFirst(visits);
}

/// [visits] newest first, keeping the given order on ties.
List<PreviousVisit> _newestFirst(List<PreviousVisit> visits) {
  final indexed = [for (var i = 0; i < visits.length; i++) (i, visits[i])];
  indexed.sort((a, b) {
    final byDate = b.$2.date.compareTo(a.$2.date);
    return byDate != 0 ? byDate : a.$1.compareTo(b.$1);
  });
  return [for (final (_, visit) in indexed) visit];
}

/// The newest visit among [records], as [visitsOf] groups them, leaving
/// out [currentStopId]'s, the stop being visited now. Null when there is no
/// previous visit.
///
/// With [beforeDay], only visits of an earlier local day than it count:
/// VISITA ANTERIOR passes today, so today's visits (e.g. the original stop
/// of a same-day reschedule) do not hide the previous day's visit (S13).
PreviousVisit? previousVisitOf(
  Iterable<CustomerRecord> records, {
  String? currentStopId,
  DateTime? beforeDay,
}) {
  final visits = visitsOf(records, excludeStopId: currentStopId);
  if (beforeDay == null) return visits.firstOrNull;
  final dayStart = DateTime(beforeDay.year, beforeDay.month, beforeDay.day);
  return visits.where((v) => v.date.toLocal().isBefore(dayStart)).firstOrNull;
}

class _VisitGroup {
  CustomerRecord? visit;
  final sales = <CustomerRecord>[];
  final payments = <CustomerRecord>[];
  final returns = <CustomerRecord>[];
  final rentalDeliveries = <CustomerRecord>[];
  final rentalPrepayments = <CustomerRecord>[];

  void add(CustomerRecord record) {
    switch (record.type) {
      case CustomerRecordType.visit:
        final current = visit;
        if (current == null || record.date.isAfter(current.date)) {
          visit = record;
        }
      case CustomerRecordType.sale:
        sales.add(record);
      case CustomerRecordType.payment:
        payments.add(record);
      case CustomerRecordType.containerMovement:
        if (record.returnedQuantity > 0) returns.add(record);
      case CustomerRecordType.rentalDelivery:
        rentalDeliveries.add(record);
      case CustomerRecordType.rentalPrepayment:
        rentalPrepayments.add(record);
      case CustomerRecordType.balanceCorrection:
        break;
    }
  }

  PreviousVisit? toPreviousVisit() {
    final visit = this.visit;
    final firstPurchase = [...sales, ...rentalDeliveries]
        .where(PreviousVisit._counts)
        .map((r) => r.date)
        .fold<DateTime?>(
          null,
          (first, date) => first == null || date.isBefore(first) ? date : first,
        );
    final date = visit?.date ?? firstPurchase;
    if (date == null) return null;
    int byDate(CustomerRecord a, CustomerRecord b) => a.date.compareTo(b.date);
    return PreviousVisit(
      date: date,
      stopId: visit?.stopId,
      outcomeName: visit?.outcomeName,
      outcomeCode: visit?.outcomeCode,
      outcomeTriggersReschedule: visit?.outcomeTriggersReschedule ?? false,
      rescheduledTo: visit?.rescheduledTo,
      observations: visit?.observations,
      sales: sales..sort(byDate),
      payments: payments..sort(byDate),
      returns: returns..sort(byDate),
      rentalDeliveries: rentalDeliveries..sort(byDate),
      rentalPrepayments: rentalPrepayments..sort(byDate),
    );
  }
}
