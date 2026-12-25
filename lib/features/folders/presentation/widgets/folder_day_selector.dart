import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/folders/domain/models/folder.dart';

/// One-letter names of the working days, by [DateTime.weekday].
const folderDayLetters = {
  DateTime.monday: 'L',
  DateTime.tuesday: 'M',
  DateTime.wednesday: 'M',
  DateTime.thursday: 'J',
  DateTime.friday: 'V',
  DateTime.saturday: 'S',
};

/// Names of the working days in a sentence, by [DateTime.weekday].
const folderDayNames = {
  DateTime.monday: 'lunes',
  DateTime.tuesday: 'martes',
  DateTime.wednesday: 'miércoles',
  DateTime.thursday: 'jueves',
  DateTime.friday: 'viernes',
  DateTime.saturday: 'sábado',
};

/// "Viernes": the day's name as a title.
String folderDayTitle(int dayOfWeek) {
  final name = folderDayNames[dayOfWeek]!;
  return '${name[0].toUpperCase()}${name.substring(1)}';
}

/// "23 clientes", or "1 cliente".
String folderCustomerCount(int count) =>
    count == 1 ? '1 cliente' : '$count clientes';

/// Picks the weekday folder to show, Monday to Saturday: six equal rounded
/// buttons with the day's letter, the selected one filled with the brand
/// color, today's marked with a dot under its letter (S14).
class FolderDaySelector extends StatelessWidget {
  const FolderDaySelector({
    super.key,
    required this.selected,
    required this.onSelected,
    this.counts = const {},
    this.today,
  });

  /// The button of [day], the whole tap target.
  static ValueKey<String> dayKey(int day) => ValueKey('folder-day-$day');

  /// Today's dot.
  static const todayDotKey = ValueKey('folder-day-today-dot');

  final int selected;
  final ValueChanged<int> onSelected;

  /// Customers per weekday, read to the screen reader; a missing day
  /// counts zero.
  final Map<int, int> counts;

  /// Today's weekday; null on Sunday, which has no folder.
  final int? today;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final day in folderWeekdays)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: _DayButton(
                key: dayKey(day),
                day: day,
                count: counts[day] ?? 0,
                selected: day == selected,
                isToday: day == today,
                onTap: () => onSelected(day),
              ),
            ),
          ),
      ],
    );
  }
}

class _DayButton extends StatelessWidget {
  const _DayButton({
    super.key,
    required this.day,
    required this.count,
    required this.selected,
    required this.isToday,
    required this.onTap,
  });

  final int day;
  final int count;
  final bool selected;
  final bool isToday;
  final VoidCallback onTap;

  static const _dotSize = 5.0;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    // The light theme's blue in both themes: white keeps over 5:1 on it.
    final background = selected ? MarilinColors.brandBlue : tokens.fill;
    final foreground = selected ? Colors.white : tokens.inkSecondary;
    final dotColor = selected
        ? Colors.white
        : tokens.vivid(MarilinColors.brandBlue);
    final label = [
      folderDayTitle(day),
      folderCustomerCount(count),
      if (isToday) 'hoy',
      if (selected) 'seleccionado',
    ].join(', ');
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    folderDayLetters[day]!,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.2,
                      fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                      color: foreground,
                    ),
                  ),
                  const SizedBox(height: 3),
                  // The same room on every day keeps the letters aligned.
                  SizedBox.square(
                    dimension: _dotSize,
                    child: isToday
                        ? DecoratedBox(
                            key: FolderDaySelector.todayDotKey,
                            decoration: BoxDecoration(
                              color: dotColor,
                              shape: BoxShape.circle,
                            ),
                          )
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
