import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/visits/domain/reschedule_time.dart';

void main() {
  // Monday 2026-11-30, 10:00.
  final monday = DateTime(2026, 11, 30, 10);

  group('rescheduleDays', () {
    test('lists the next 7 days without Sunday, as dates', () {
      expect(rescheduleDays(monday), [
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 2),
        DateTime(2026, 12, 3),
        DateTime(2026, 12, 4),
        DateTime(2026, 12, 5),
        DateTime(2026, 12, 7),
      ]);
    });

    test('from a Saturday it skips the next day and ends a week later', () {
      final saturday = DateTime(2026, 12, 5, 18);
      expect(rescheduleDays(saturday), [
        DateTime(2026, 12, 7),
        DateTime(2026, 12, 8),
        DateTime(2026, 12, 9),
        DateTime(2026, 12, 10),
        DateTime(2026, 12, 11),
        DateTime(2026, 12, 12),
      ]);
    });
  });

  group('checkRescheduleDay', () {
    test('allows tomorrow and the seventh day', () {
      expect(
        checkRescheduleDay(now: monday, day: DateTime(2026, 12, 1)),
        isNull,
      );
      expect(
        checkRescheduleDay(now: monday, day: DateTime(2026, 12, 7)),
        isNull,
      );
    });

    test('ignores the time of the day', () {
      expect(
        checkRescheduleDay(now: monday, day: DateTime(2026, 12, 2, 23, 59)),
        isNull,
      );
    });

    test('rejects today, the past and past the seventh day', () {
      for (final day in [
        DateTime(2026, 11, 30),
        DateTime(2026, 11, 29),
        DateTime(2026, 12, 8),
      ]) {
        expect(
          checkRescheduleDay(now: monday, day: day),
          RescheduleDayError.outOfRange,
          reason: '$day',
        );
      }
    });

    test('rejects a Sunday inside the window', () {
      expect(
        checkRescheduleDay(now: monday, day: DateTime(2026, 12, 6)),
        RescheduleDayError.sunday,
      );
    });

    test('counts days across a daylight or month change by date', () {
      final lastOfMonth = DateTime(2026, 12, 31, 23, 30);
      expect(
        checkRescheduleDay(now: lastOfMonth, day: DateTime(2027, 1, 7)),
        isNull,
      );
      expect(
        checkRescheduleDay(now: lastOfMonth, day: DateTime(2027, 1, 8)),
        RescheduleDayError.outOfRange,
      );
    });
  });

  test('messages name the rule', () {
    expect(
      rescheduleDayMessage(RescheduleDayError.outOfRange),
      'Elegí un día dentro de los próximos 7 días.',
    );
    expect(
      rescheduleDayMessage(RescheduleDayError.sunday),
      'Los domingos no hay reparto.',
    );
  });
}
