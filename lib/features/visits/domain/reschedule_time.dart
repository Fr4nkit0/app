/// Why a reschedule time is not allowed: a reschedule for today must fall
/// later the same day (the app creates the new stop on today's route).
enum RescheduleTimeError { otherDay, notLater }

/// Returns why [at] cannot be a reschedule time at [now], or null when it
/// can: it must fall later on the same day.
RescheduleTimeError? checkRescheduleTime({
  required DateTime now,
  required DateTime at,
}) {
  final sameDay =
      at.year == now.year && at.month == now.month && at.day == now.day;
  if (!sameDay) return RescheduleTimeError.otherDay;
  if (!at.isAfter(now)) return RescheduleTimeError.notLater;
  return null;
}

/// Driver-facing copy for why a reschedule time is not allowed.
String rescheduleTimeMessage(RescheduleTimeError error) => switch (error) {
  RescheduleTimeError.otherDay => 'Solo se puede reprogramar para hoy.',
  RescheduleTimeError.notLater => 'Elegí una hora posterior a la actual.',
};

/// How many days ahead a visit can be rescheduled to another day.
const rescheduleDayWindow = 7;

/// Why a day is not allowed for a reschedule to another day.
enum RescheduleDayError { outOfRange, sunday }

DateTime _date(DateTime at) => DateTime(at.year, at.month, at.day);

/// The days a visit can be rescheduled to at [now], as dates: from tomorrow
/// to [rescheduleDayWindow] days ahead, without Sundays (no delivery).
List<DateTime> rescheduleDays(DateTime now) {
  final today = _date(now);
  return [
    for (var offset = 1; offset <= rescheduleDayWindow; offset++)
      // Built from the calendar fields so a daylight change keeps midnight.
      DateTime(today.year, today.month, today.day + offset),
  ].where((day) => day.weekday != DateTime.sunday).toList();
}

/// Returns why [day] (its time is ignored) cannot be a reschedule day at
/// [now], or null when it can.
RescheduleDayError? checkRescheduleDay({
  required DateTime now,
  required DateTime day,
}) {
  final target = _date(day);
  final today = _date(now);
  final last = DateTime(
    today.year,
    today.month,
    today.day + rescheduleDayWindow,
  );
  if (!target.isAfter(today) || target.isAfter(last)) {
    return RescheduleDayError.outOfRange;
  }
  if (target.weekday == DateTime.sunday) return RescheduleDayError.sunday;
  return null;
}

/// Driver-facing copy for why a reschedule day is not allowed.
String rescheduleDayMessage(RescheduleDayError error) => switch (error) {
  RescheduleDayError.outOfRange =>
    'Elegí un día dentro de los próximos $rescheduleDayWindow días.',
  RescheduleDayError.sunday => 'Los domingos no hay reparto.',
};

/// A reschedule to another day: the server adds the stop to that day's
/// route, at [hour]:[minute] when given.
class DayReschedule {
  const DayReschedule(this.day, {this.hour, this.minute})
    : assert((hour == null) == (minute == null));

  final DateTime day;
  final int? hour;
  final int? minute;

  bool get hasTime => hour != null;
}
