import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/visits/domain/reschedule_time.dart';

/// Picker field for the time of a reschedule: required and later today for
/// today, optional and any time for another [day].
class VisitRescheduleTimeField extends StatelessWidget {
  const VisitRescheduleTimeField({
    super.key,
    required this.selected,
    required this.onTap,
    this.day,
    this.error,
  });

  final TimeOfDay? selected;
  final VoidCallback onTap;

  /// The other day the stop is rescheduled to, or null for today.
  final DateTime? day;
  final RescheduleTimeError? error;

  static String? messageFor(RescheduleTimeError? error) =>
      error == null ? null : rescheduleTimeMessage(error);

  @override
  Widget build(BuildContext context) {
    final time = selected;
    final isToday = day == null;
    final clock = time == null
        ? null
        : '${time.hour.toString().padLeft(2, '0')}:'
              '${time.minute.toString().padLeft(2, '0')}';
    final label = clock == null
        ? (isToday ? 'Elegir hora' : 'Sin hora')
        : (isToday ? 'Hoy, $clock' : clock);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: isToday
              ? 'HORA DE LA NUEVA PARADA (HOY)'
              : 'HORA (OPCIONAL)',
          errorText: messageFor(error),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 12,
          ),
          suffixIcon: const Icon(
            Icons.schedule_rounded,
            color: MarilinColors.brandBlue,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: time == null ? context.marilin.textMuted : null,
          ),
        ),
      ),
    );
  }
}
