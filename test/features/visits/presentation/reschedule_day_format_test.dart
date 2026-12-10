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
}
