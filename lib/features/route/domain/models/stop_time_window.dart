import 'package:flutter/foundation.dart';

/// The window the customer prefers to be visited in on the route's weekday
/// ("Opciones de horario"), with both ends as `HH:mm`. Only informative:
/// the stops are still ordered by their scheduled time.
@immutable
class StopTimeWindow {
  const StopTimeWindow({required this.start, required this.end});

  final String start;
  final String end;

  /// e.g. "08:15 – 10:30".
  String get label => '$start – $end';

  @override
  bool operator ==(Object other) =>
      other is StopTimeWindow && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);
}
