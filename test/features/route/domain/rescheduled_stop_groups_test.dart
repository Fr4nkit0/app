import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/domain/rescheduled_stop_groups.dart';
import 'package:app/features/visits/domain/reschedule_time.dart';

RouteStop _stop(
  String id, {
  StopStatus status = StopStatus.rescheduled,
  String? rescheduledFromStopId,
  DateTime? rescheduledFromDate,
  DayReschedule? rescheduledToDay,
}) => RouteStop(
  id: id,
  customer: Customer(
    id: 'c-$id',
    name: 'Customer $id',
    addresses: const [],
    preferences: const [],
  ),
  status: status,
  scheduledAt: DateTime(2026, 12, 9, 9),
  rescheduledFromStopId: rescheduledFromStopId,
  rescheduledFromDate: rescheduledFromDate,
  rescheduledToDay: rescheduledToDay,
);

/// Each group as "kind day: ids", "today" for today's; records holding
/// lists would compare the lists by identity.
List<String> _shape(List<RescheduledStopGroup> groups) => [
  for (final g in groups)
    '${switch (g.kind) {
      RescheduledStopGroupKind.today => 'today',
      RescheduledStopGroupKind.fromDay => 'from ${g.day}',
      RescheduledStopGroupKind.toDay => 'to ${g.day}',
    }}: ${[for (final s in g.stops) s.id].join(',')}',
];

String _day(DateTime day, List<String> ids) => 'to $day: ${ids.join(',')}';

String _from(DateTime day, List<String> ids) => 'from $day: ${ids.join(',')}';

String _today(List<String> ids) => 'today: ${ids.join(',')}';

void main() {
  test('same-day reschedules and replacements go to today, other days '
      'follow in day order', () {
    final groups = groupRescheduledStops([
      _stop('tue', rescheduledToDay: DayReschedule(DateTime(2026, 12, 15))),
      _stop('same'),
      _stop('fri', rescheduledToDay: DayReschedule(DateTime(2026, 12, 11))),
      _stop(
        'replacement',
        status: StopStatus.pending,
        rescheduledFromStopId: 'x',
      ),
      _stop(
        'tue-late',
        rescheduledToDay: DayReschedule(
          DateTime(2026, 12, 15),
          hour: 16,
          minute: 30,
        ),
      ),
    ]);

    expect(_shape(groups), [
      _today(['same', 'replacement']),
      _day(DateTime(2026, 12, 11), ['fri']),
      _day(DateTime(2026, 12, 15), ['tue', 'tue-late']),
    ]);
  });

  test('a day with a time of day groups with the same date', () {
    final groups = groupRescheduledStops([
      _stop('a', rescheduledToDay: DayReschedule(DateTime(2026, 12, 15, 10))),
      _stop('b', rescheduledToDay: DayReschedule(DateTime(2026, 12, 15))),
    ]);

    expect(_shape(groups), [
      _day(DateTime(2026, 12, 15), ['a', 'b']),
    ]);
  });

  test('empty groups are left out', () {
    expect(
      _shape(
        groupRescheduledStops([
          _stop('a', rescheduledToDay: DayReschedule(DateTime(2026, 12, 15))),
        ]),
      ),
      [
        _day(DateTime(2026, 12, 15), ['a']),
      ],
    );
    expect(_shape(groupRescheduledStops([_stop('a')])), [
      _today(['a']),
    ]);
    expect(groupRescheduledStops(const []), isEmpty);
  });

  test('a replacement that carries another day still counts for today', () {
    // The replacement stands for a same-day reschedule; only the original
    // rescheduled stop belongs to another day.
    final groups = groupRescheduledStops([
      _stop('r', status: StopStatus.done, rescheduledFromStopId: 'x'),
    ]);

    expect(_shape(groups), [
      _today(['r']),
    ]);
  });

  test('stops from another day get one section per origin day, after '
      "today's and before the other target days, pending or visited (S12)", () {
    final monday = DateTime(2026, 12, 7);
    final groups = groupRescheduledStops([
      _stop(
        'from-pending',
        status: StopStatus.pending,
        rescheduledFromDate: monday,
      ),
      _stop('same'),
      _stop('fri', rescheduledToDay: DayReschedule(DateTime(2026, 12, 11))),
      _stop('from-done', status: StopStatus.done, rescheduledFromDate: monday),
    ]);

    expect(_shape(groups), [
      _today(['same']),
      _from(monday, ['from-pending', 'from-done']),
      _day(DateTime(2026, 12, 11), ['fri']),
    ]);
  });

  test('origin days go newest first, grouped by date only, keeping route '
      'order inside each (S12)', () {
    final groups = groupRescheduledStops([
      _stop(
        'walter',
        status: StopStatus.pending,
        rescheduledFromDate: DateTime(2026, 12, 8, 9, 30),
      ),
      _stop(
        'diego',
        status: StopStatus.pending,
        rescheduledFromDate: DateTime(2026, 12, 4),
      ),
      _stop('ana'),
      _stop(
        'andrea',
        status: StopStatus.done,
        rescheduledFromDate: DateTime(2026, 12, 8, 17),
      ),
      _stop('gym', status: StopStatus.pending, rescheduledFromStopId: 'x'),
    ]);

    expect(_shape(groups), [
      _today(['ana', 'gym']),
      _from(DateTime(2026, 12, 8), ['walter', 'andrea']),
      _from(DateTime(2026, 12, 4), ['diego']),
    ]);
    expect(groups.first.isToday, isTrue);
    expect(groups.first.day, isNull);
  });

  test('a stop from another day rescheduled again to another day goes to '
      'that target day', () {
    final groups = groupRescheduledStops([
      _stop(
        'again',
        rescheduledFromDate: DateTime(2026, 12, 8),
        rescheduledToDay: DayReschedule(DateTime(2026, 12, 11)),
      ),
    ]);

    expect(_shape(groups), [
      _day(DateTime(2026, 12, 11), ['again']),
    ]);
  });
}
