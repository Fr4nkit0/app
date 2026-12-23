import 'package:flutter/material.dart';

import 'package:app/features/folders/domain/models/folder.dart';

/// Short names of the working days, by [DateTime.weekday].
const folderDayShortLabels = {
  DateTime.monday: 'Lun',
  DateTime.tuesday: 'Mar',
  DateTime.wednesday: 'Mié',
  DateTime.thursday: 'Jue',
  DateTime.friday: 'Vie',
  DateTime.saturday: 'Sáb',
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

/// Picks the weekday folder to show, Monday to Saturday.
class FolderDaySelector extends StatelessWidget {
  const FolderDaySelector({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<int>(
      showSelectedIcon: false,
      expandedInsets: EdgeInsets.zero,
      style: const ButtonStyle(
        visualDensity: VisualDensity.compact,
        padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 2)),
      ),
      segments: [
        for (final day in folderWeekdays)
          ButtonSegment(
            value: day,
            label: Text(
              folderDayShortLabels[day]!,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.visible,
            ),
          ),
      ],
      selected: {selected},
      onSelectionChanged: (days) => onSelected(days.single),
    );
  }
}
