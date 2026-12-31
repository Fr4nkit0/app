import 'package:flutter/foundation.dart';

/// Where a rescheduled visit was moved to (field-test-7 S2): later the same
/// day, at the time of the stop the reschedule added, or another day, with
/// its time when the driver chose one.
@immutable
class RescheduleTarget {
  const RescheduleTarget(this.at, {this.hasTime = false});

  /// The day, and the time when [hasTime]; local midnight otherwise.
  final DateTime at;

  /// Whether [at] carries a time the driver chose.
  final bool hasTime;

  @override
  bool operator ==(Object other) =>
      other is RescheduleTarget && other.at == at && other.hasTime == hasTime;

  @override
  int get hashCode => Object.hash(at, hasTime);

  @override
  String toString() => 'RescheduleTarget($at, hasTime: $hasTime)';
}
