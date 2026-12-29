import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/visits/domain/models/visit_summary.dart';
import 'package:app/features/visits/domain/reschedule_time.dart';
import 'stop_status.dart';
import 'stop_time_window.dart';

class RouteStop {
  final String id;
  final Customer customer;
  final StopStatus status;
  final DateTime scheduledAt;

  /// False when the server gave the stop no scheduled time.
  final bool hasScheduledTime;

  /// Stop this one was rescheduled from, when it was.
  final String? rescheduledFromStopId;

  /// Scheduled time of the stop this one was rescheduled from.
  final DateTime? rescheduledFromAt;

  /// Scheduled time of the stop this one was rescheduled to, when it was.
  final DateTime? rescheduledToAt;

  /// Day of the route this stop was rescheduled from, when it came from
  /// another day (its original stop is not on the device).
  final DateTime? rescheduledFromDate;

  /// The other day this stop's visit was rescheduled to, when it was.
  final DayReschedule? rescheduledToDay;

  /// What the visit recorded; null until a visit is recorded at the stop.
  final VisitSummary? visit;

  /// True when the admin scheduled a visit at this stop. It is not an
  /// order: the visit works as any other.
  final bool isRequested;

  /// The admin's note for a requested visit.
  final String? note;

  /// True when the stop was moved to this route to cover another driver.
  final bool isCover;

  /// The owner driver's display name of a covered stop.
  final String? coveredDriverName;

  /// True for a stop the driver added to today's route from the app (S5).
  /// Display only; a reschedule of it does not inherit it.
  final bool addedByDriver;

  /// The customer's preferred window for the route's weekday, when it has
  /// one with a start and an end (S7).
  final StopTimeWindow? timeWindow;

  /// The stop's 1-based number in the route order (position, then time,
  /// then download order). It does not change when the stop is visited, so
  /// the driver keeps the reference to the original order; null when the
  /// stop was not read from a route.
  final int? routeNumber;

  /// True for the stop a same-day reschedule added in place of another one:
  /// it stands for the reschedule in the route (S2).
  bool get isReplacement => rescheduledFromStopId != null;

  /// True for a stop that came into this route from another day's (S11):
  /// its original stop is not on the device, only its day.
  bool get isFromAnotherDay =>
      rescheduledFromStopId == null && rescheduledFromDate != null;

  /// True while the reschedule is still to attend: the replacement shows
  /// red, like a stop closed without a delivery, until it is visited (S2).
  bool get isPendingReplacement =>
      isReplacement && status == StopStatus.pending;

  /// True while the stop is still to visit in the day's count: pending and
  /// not a replacement. A pending replacement counts as visited, since the
  /// visit already happened and only the reschedule is left (L10).
  bool get countsAsPending => status == StopStatus.pending && !isReplacement;

  /// The time shown on the stop: the customer's window, else the scheduled
  /// time as "HH:mm"; null when there is neither.
  String? get timeLabel {
    final window = timeWindow;
    if (window != null) return window.label;
    if (!hasScheduledTime) return null;
    return '${scheduledAt.hour.toString().padLeft(2, '0')}:'
        '${scheduledAt.minute.toString().padLeft(2, '0')}';
  }

  const RouteStop({
    required this.id,
    required this.customer,
    required this.status,
    required this.scheduledAt,
    this.hasScheduledTime = true,
    this.rescheduledFromStopId,
    this.rescheduledFromAt,
    this.rescheduledToAt,
    this.rescheduledFromDate,
    this.rescheduledToDay,
    this.visit,
    this.isRequested = false,
    this.note,
    this.isCover = false,
    this.coveredDriverName,
    this.addedByDriver = false,
    this.timeWindow,
    this.routeNumber,
  });

  RouteStop copyWith({StopStatus? status}) => RouteStop(
    id: id,
    customer: customer,
    status: status ?? this.status,
    scheduledAt: scheduledAt,
    hasScheduledTime: hasScheduledTime,
    rescheduledFromStopId: rescheduledFromStopId,
    rescheduledFromAt: rescheduledFromAt,
    rescheduledToAt: rescheduledToAt,
    rescheduledFromDate: rescheduledFromDate,
    rescheduledToDay: rescheduledToDay,
    visit: visit,
    isRequested: isRequested,
    note: note,
    isCover: isCover,
    coveredDriverName: coveredDriverName,
    addedByDriver: addedByDriver,
    timeWindow: timeWindow,
    routeNumber: routeNumber,
  );
}
