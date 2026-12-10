import 'package:flutter/foundation.dart';

import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';

/// A section of the «Reprogramadas» list: the stops rescheduled for [day],
/// or for today when [day] is null (S5).
@immutable
class RescheduledStopGroup {
  const RescheduledStopGroup({required this.day, required this.stops});

  /// The target date (no time of day); null for today.
  final DateTime? day;

  final List<RouteStop> stops;

  bool get isToday => day == null;
}

/// Splits the stops of the «Reprogramadas» filter into sections (S5): first
/// today's (same-day reschedules, the stops that replace them and the stops
/// rescheduled into today from another day, S11), then one
/// per other target day, in day order. A stop belongs to another day when
/// it is rescheduled with a [RouteStop.rescheduledToDay]. Stops keep their
/// order inside a section; empty sections are left out.
List<RescheduledStopGroup> groupRescheduledStops(List<RouteStop> stops) {
  final today = <RouteStop>[];
  final byDay = <DateTime, List<RouteStop>>{};
  for (final stop in stops) {
    final target = stop.rescheduledToDay?.day;
    if (stop.status == StopStatus.rescheduled && target != null) {
      final day = DateTime(target.year, target.month, target.day);
      (byDay[day] ??= []).add(stop);
    } else {
      today.add(stop);
    }
  }
  final days = byDay.keys.toList()..sort();
  return [
    if (today.isNotEmpty) RescheduledStopGroup(day: null, stops: today),
    for (final day in days) RescheduledStopGroup(day: day, stops: byDay[day]!),
  ];
}
