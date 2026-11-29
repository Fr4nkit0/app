import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/visits/presentation/reschedule_day_format.dart';
import 'package:app/features/visits/presentation/visit_outcome_display.dart';

/// Shows a stop's reschedule link: the original names the time, or the other
/// day, it was rescheduled to and the new stop the time, or the other day, it
/// was rescheduled from.
class StopRescheduleLabel extends StatelessWidget {
  const StopRescheduleLabel({super.key, required this.stop});

  final RouteStop stop;

  /// Null when the stop has no reschedule to show.
  static String? textFor(RouteStop stop) {
    if (stop.status == StopStatus.rescheduled) {
      final toDay = stop.rescheduledToDay;
      if (toDay != null) {
        final time = formatDayRescheduleTime(toDay);
        final day = 'Reprogramada para el ${formatWeekdayDate(toDay.day)}';
        return time == null ? day : '$day a las $time';
      }
      final to = stop.rescheduledToAt;
      return to == null
          ? 'Reprogramada'
          : 'Reprogramada para las ${formatClockTime(to)}';
    }
    if (stop.rescheduledFromStopId == null) {
      // A stop from another day's route has no local origin, only its day.
      final fromDate = stop.rescheduledFromDate;
      return fromDate == null
          ? null
          : 'Reprogramada desde el ${formatWeekdayDate(fromDate)}';
    }
    final from = stop.rescheduledFromAt;
    if (from == null) return 'Reprogramada';
    return 'Reprogramada desde las ${formatClockTime(from)}';
  }

  @override
  Widget build(BuildContext context) {
    final text = textFor(stop);
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.event_repeat_rounded,
            size: 14,
            color: MarilinColors.brandBlue,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: MarilinColors.brandBlue,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
