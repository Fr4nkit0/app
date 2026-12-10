import 'package:app/features/visits/domain/reschedule_time.dart';

// Hand-written Spanish names: the app does not initialize intl's date
// symbols, so DateFormat('es') would fail at runtime and in tests.
const _weekdays = [
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo',
];

const _shortWeekdays = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];

String _dayMonth(DateTime day) => '${day.day}/${day.month}';

String _twoDigits(int value) => value.toString().padLeft(2, '0');

/// [day] as its weekday and date, e.g. "miércoles 2/12".
String formatWeekdayDate(DateTime day) =>
    '${_weekdays[day.weekday - 1]} ${_dayMonth(day)}';

/// [day] as its capitalized weekday and date, for a title, e.g.
/// "Martes 15/12".
String formatTitleWeekdayDate(DateTime day) {
  final weekday = _weekdays[day.weekday - 1];
  return '${weekday[0].toUpperCase()}${weekday.substring(1)} ${_dayMonth(day)}';
}

/// [day] as its short weekday and date, e.g. "Mié 2/12".
String formatShortWeekdayDate(DateTime day) =>
    '${_shortWeekdays[day.weekday - 1]} ${_dayMonth(day)}';

/// The time of [reschedule] as "HH:mm", or null when it has none.
String? formatDayRescheduleTime(DayReschedule reschedule) => reschedule.hasTime
    ? '${_twoDigits(reschedule.hour!)}:${_twoDigits(reschedule.minute!)}'
    : null;

/// How long ago [day] was, in calendar days from [now]: "hoy", "ayer" or
/// "hace 7 días".
String formatDaysAgo(DateTime day, DateTime now) {
  // UTC dates, so a daylight-saving change does not shorten a day.
  final days = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
  return switch (days) {
    <= 0 => 'hoy',
    1 => 'ayer',
    _ => 'hace $days días',
  };
}
