import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/visits/presentation/reschedule_day_format.dart';

void main() {
  test('formatTitleWeekdayDate capitalizes the full weekday', () {
    expect(formatTitleWeekdayDate(DateTime(2026, 12, 15)), 'Martes 15/12');
    expect(formatTitleWeekdayDate(DateTime(2026, 12, 9)), 'Miércoles 9/12');
    expect(formatTitleWeekdayDate(DateTime(2026, 12, 12)), 'Sábado 12/12');
  });

  test('formatWeekdayDate keeps the lowercase weekday', () {
    expect(formatWeekdayDate(DateTime(2026, 12, 15)), 'martes 15/12');
  });

  test('formatDaysAgo counts calendar days back from now', () {
    final now = DateTime(2026, 12, 9, 8);
    expect(formatDaysAgo(DateTime(2026, 12, 9, 23), now), 'hoy');
    expect(formatDaysAgo(DateTime(2026, 12, 8, 23), now), 'ayer');
    expect(formatDaysAgo(DateTime(2026, 12, 2, 10), now), 'hace 7 días');
    // Across a month and a daylight-saving change.
    expect(formatDaysAgo(DateTime(2026, 10, 30), now), 'hace 40 días');
  });
}
