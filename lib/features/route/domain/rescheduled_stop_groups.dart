import 'package:flutter/foundation.dart';

import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';

/// What a section of the «Reprogramadas» list holds (S5, S12).
enum RescheduledStopGroupKind {
  /// Same-day reschedules done today and the stops that replace them.
  today,

  /// Stops that came into today from another day; [RescheduledStopGroup.day]
  /// is that origin day.
  fromDay,

  /// Stops rescheduled to another day; [RescheduledStopGroup.day] is that
  /// target day.
  toDay,
}

/// A section of the «Reprogramadas» list (S5, S12).
@immutable
class RescheduledStopGroup {
  const RescheduledStopGroup({
    required this.kind,
    required this.day,
    required this.stops,
  }) : assert((kind == RescheduledStopGroupKind.today) == (day == null));

  final RescheduledStopGroupKind kind;

  /// The origin or target date (no time of day); null for today's.
  final DateTime? day;

  final List<RouteStop> stops;

  bool get isToday => kind == RescheduledStopGroupKind.today;
}

/// Splits the stops of the «Reprogramadas» filter into sections, in this
/// order (S12, decision "Hoy primero"):
/// 1. today's: same-day reschedules and the stops that replace them;
/// 2. one per origin day for the stops that came into today from another
///    day ([RouteStop.isFromAnotherDay]), newest origin first;
/// 3. one per target day for the stops rescheduled with a
///    [RouteStop.rescheduledToDay], in day order (S5).
/// Stops keep their order inside a section; empty sections are left out.
List<RescheduledStopGroup> groupRescheduledStops(List<RouteStop> stops) {
  final today = <RouteStop>[];
  final byOrigin = <DateTime, List<RouteStop>>{};
  final byTarget = <DateTime, List<RouteStop>>{};
  for (final stop in stops) {
    final target = stop.rescheduledToDay?.day;
    final origin = stop.rescheduledFromDate;
    if (stop.status == StopStatus.rescheduled && target != null) {
      (byTarget[_dateOnly(target)] ??= []).add(stop);
    } else if (stop.isFromAnotherDay && origin != null) {
      (byOrigin[_dateOnly(origin)] ??= []).add(stop);
    } else {
      today.add(stop);
    }
  }
  final origins = byOrigin.keys.toList()..sort((a, b) => b.compareTo(a));
  final targets = byTarget.keys.toList()..sort();
  return [
    if (today.isNotEmpty)
      RescheduledStopGroup(
        kind: RescheduledStopGroupKind.today,
        day: null,
        stops: today,
      ),
    for (final day in origins)
      RescheduledStopGroup(
        kind: RescheduledStopGroupKind.fromDay,
        day: day,
        stops: byOrigin[day]!,
      ),
    for (final day in targets)
      RescheduledStopGroup(
        kind: RescheduledStopGroupKind.toDay,
        day: day,
        stops: byTarget[day]!,
      ),
  ];
}

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);
