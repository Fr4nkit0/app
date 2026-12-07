/// 'YYYY-MM-DD' of [day].
String dayString(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

/// [day] of the month [months] after [from]'s, clamped to that month's last
/// day (Jan 31 + 1 month = Feb 28 or 29).
DateTime _addMonths(DateTime from, int months, int day) {
  final firstOfMonth = DateTime(from.year, from.month + months);
  final lastDay = DateTime(firstOfMonth.year, firstOfMonth.month + 1, 0).day;
  return DateTime(
    firstOfMonth.year,
    firstOfMonth.month,
    day > lastDay ? lastDay : day,
  );
}

/// [day] of the month [months] after [from]'s, clamped to that month's
/// last day: the charge day of a later period (S6, #7).
DateTime addMonthsOnDay(DateTime from, int months, int day) =>
    _addMonths(from, months, day);

/// The first charge of a rental started on [startedOn]: the same day next
/// month, clamped to the end of the month (S17 a).
String sameDayNextMonth(DateTime startedOn) =>
    dayString(_addMonths(startedOn, 1, startedOn.day));

/// The next charge once the charge day [chargeOn] ('YYYY-MM-DD') is loaded
/// on [today]: [chargeOn] itself when it is later; today or a past day is
/// charged right away by the server, so the next one is the first month
/// after [today] on that day, clamped to the end of the month (S17 b).
String nextChargeFrom(String chargeOn, DateTime today) {
  final start = DateTime.parse(chargeOn);
  final todayString = dayString(today);
  var months = 0;
  var next = start;
  while (dayString(next).compareTo(todayString) <= 0) {
    months++;
    next = _addMonths(start, months, start.day);
  }
  return dayString(next);
}
