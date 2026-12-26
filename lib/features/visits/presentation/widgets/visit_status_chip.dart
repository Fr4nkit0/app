import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/history/domain/models/reschedule_target.dart';
import 'package:app/features/visits/presentation/visit_outcome_display.dart';

/// The color of a visit [status] for text and icons: lifted in dark mode so
/// it keeps its contrast (field-test-7 S1).
Color visitStatusColor(BuildContext context, VisitStatus status) =>
    context.marilin.vivid(switch (status) {
      VisitStatus.absent => MarilinColors.absent,
      VisitStatus.rescheduled => MarilinColors.rescheduled,
    });

/// The wash behind a visit [status]: amber for an absent customer, violet
/// for a reschedule.
Color visitStatusWash(BuildContext context, VisitStatus status) =>
    context.marilin.soft(switch (status) {
      VisitStatus.absent => MarilinColors.warning.withValues(alpha: 0.16),
      VisitStatus.rescheduled => MarilinColors.rescheduled.withValues(
        alpha: 0.12,
      ),
    });

/// Marks a visit that was absent or rescheduled (field-test-7 S1), with
/// where a reschedule was moved to when known (S2).
class VisitStatusChip extends StatelessWidget {
  const VisitStatusChip({super.key, required this.status, this.rescheduledTo});

  final VisitStatus status;
  final RescheduleTarget? rescheduledTo;

  @override
  Widget build(BuildContext context) {
    final color = visitStatusColor(context, status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: visitStatusWash(context, status),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(status.icon, size: 16, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              visitStatusText(status, to: rescheduledTo),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
