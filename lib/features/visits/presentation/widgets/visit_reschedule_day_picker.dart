import 'package:flutter/material.dart';

import 'package:app/features/visits/domain/reschedule_time.dart';
import 'package:app/features/visits/presentation/reschedule_day_format.dart';

/// Horizontal choice of the day a visit is rescheduled to: today first,
/// unless [allowsToday] is false, then each allowed day ahead. Reports null
/// for today.
class VisitRescheduleDayPicker extends StatelessWidget {
  const VisitRescheduleDayPicker({
    super.key,
    required this.today,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.error,
    this.allowsToday = true,
  });

  /// Shown when today is not offered (after a container return, S2).
  static const onlyOtherDayHint =
      'Con devolución de envases, solo se reprograma a otro día.';

  /// The current moment; only its date is used.
  final DateTime today;

  /// The days ahead that can be picked, as dates.
  final List<DateTime> options;

  /// The picked day, or null for today.
  final DateTime? selected;

  final ValueChanged<DateTime?> onSelected;

  /// Why [selected] is not allowed, shown under the chips.
  final RescheduleDayError? error;

  /// Today can be picked; false after a container return (S2).
  final bool allowsToday;

  /// "Mañana" for the day after [today], else e.g. "Mié 2/12".
  static String labelFor(DateTime day, {required DateTime today}) {
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    final isTomorrow =
        day.year == tomorrow.year &&
        day.month == tomorrow.month &&
        day.day == tomorrow.day;
    return isTomorrow ? 'Mañana' : formatShortWeekdayDate(day);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dayError = error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'DÍA DE LA NUEVA PARADA',
          style: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              if (allowsToday)
                _chip(label: 'Hoy', isSelected: selected == null, day: null),
              for (final (index, day) in options.indexed) ...[
                if (allowsToday || index > 0) const SizedBox(width: 8),
                _chip(
                  label: labelFor(day, today: today),
                  isSelected: selected != null && _sameDate(selected!, day),
                  day: day,
                ),
              ],
            ],
          ),
        ),
        if (!allowsToday) ...[
          const SizedBox(height: 6),
          Text(
            onlyOtherDayHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (dayError != null) ...[
          const SizedBox(height: 6),
          Text(
            rescheduleDayMessage(dayError),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
      ],
    );
  }

  Widget _chip({
    required String label,
    required bool isSelected,
    required DateTime? day,
  }) => ChoiceChip(
    label: Text(label),
    selected: isSelected,
    showCheckmark: false,
    onSelected: (_) => onSelected(day),
  );

  static bool _sameDate(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}
