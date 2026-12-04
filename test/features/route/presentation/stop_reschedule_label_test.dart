import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/widgets/stop_reschedule_label.dart';
import 'package:app/features/visits/domain/reschedule_time.dart';

RouteStop _stop({
  StopStatus status = StopStatus.pending,
  String? rescheduledFromStopId,
  DateTime? rescheduledFromAt,
  DateTime? rescheduledToAt,
  DateTime? rescheduledFromDate,
  DayReschedule? rescheduledToDay,
}) => RouteStop(
  id: 's-1',
  customer: Customer(
    id: 'c-1',
    name: 'Kiosco Norte',
    addresses: const [],
    preferences: const [],
  ),
  status: status,
  scheduledAt: DateTime(2026, 11, 30, 9),
  rescheduledFromStopId: rescheduledFromStopId,
  rescheduledFromAt: rescheduledFromAt,
  rescheduledToAt: rescheduledToAt,
  rescheduledFromDate: rescheduledFromDate,
  rescheduledToDay: rescheduledToDay,
);

void main() {
  group('another day', () {
    test('an origin rescheduled to another day names the day', () {
      final stop = _stop(
        status: StopStatus.rescheduled,
        rescheduledToDay: DayReschedule(DateTime(2026, 12, 2)),
      );

      expect(
        StopRescheduleLabel.textFor(stop),
        'Reprogramada para el miércoles 2/12',
      );
    });

    test('an origin rescheduled to another day with a time names both', () {
      final stop = _stop(
        status: StopStatus.rescheduled,
        rescheduledToDay: DayReschedule(
          DateTime(2026, 12, 2),
          hour: 9,
          minute: 5,
        ),
      );

      expect(
        StopRescheduleLabel.textFor(stop),
        'Reprogramada para el miércoles 2/12 a las 09:05',
      );
    });

    test('the other day takes precedence over a same-day time', () {
      final stop = _stop(
        status: StopStatus.rescheduled,
        rescheduledToAt: DateTime(2026, 11, 30, 16, 30),
        rescheduledToDay: DayReschedule(DateTime(2026, 12, 5)),
      );

      expect(
        StopRescheduleLabel.textFor(stop),
        'Reprogramada para el sábado 5/12',
      );
    });

    test('a stop that came from another day names that day', () {
      final stop = _stop(rescheduledFromDate: DateTime(2026, 11, 30));

      expect(
        StopRescheduleLabel.textFor(stop),
        'Reprogramada desde el lunes 30/11',
      );
    });

    testWidgets('the label shows the text', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StopRescheduleLabel(
              stop: _stop(rescheduledFromDate: DateTime(2026, 11, 30)),
            ),
          ),
        ),
      );

      expect(find.text('Reprogramada desde el lunes 30/11'), findsOneWidget);
    });
  });

  group('pending replacement (S2)', () {
    test('a pending new stop of today names its own time', () {
      final stop = _stop(
        rescheduledFromStopId: 's-0',
        rescheduledFromAt: DateTime(2026, 11, 30, 10, 15),
      );

      expect(StopRescheduleLabel.textFor(stop), 'Reprogramada para las 09:00');
    });

    test('a pending new stop without a scheduled time says only '
        'rescheduled', () {
      final stop = RouteStop(
        id: 's-1',
        customer: Customer(
          id: 'c-1',
          name: 'Kiosco Norte',
          addresses: const [],
          preferences: const [],
        ),
        status: StopStatus.pending,
        scheduledAt: DateTime(2026, 11, 30),
        hasScheduledTime: false,
        rescheduledFromStopId: 's-0',
      );

      expect(StopRescheduleLabel.textFor(stop), 'Reprogramada');
    });

    testWidgets('the label of a pending new stop is red', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StopRescheduleLabel(
              stop: _stop(rescheduledFromStopId: 's-0'),
            ),
          ),
        ),
      );

      final text = tester.widget<Text>(
        find.text('Reprogramada para las 09:00'),
      );
      expect(text.style?.color, MarilinColors.destructive);
    });

    testWidgets('the label of an attended new stop stays blue', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StopRescheduleLabel(
              stop: _stop(
                status: StopStatus.done,
                rescheduledFromStopId: 's-0',
                rescheduledFromAt: DateTime(2026, 11, 30, 8),
              ),
            ),
          ),
        ),
      );

      final text = tester.widget<Text>(
        find.text('Reprogramada desde las 08:00'),
      );
      expect(text.style?.color, MarilinColors.brandBlue);
    });
  });

  group('same day (unchanged)', () {
    test('an origin rescheduled later today names the time', () {
      final stop = _stop(
        status: StopStatus.rescheduled,
        rescheduledToAt: DateTime(2026, 11, 30, 16, 30),
      );

      expect(StopRescheduleLabel.textFor(stop), 'Reprogramada para las 16:30');
    });

    test('an origin without a known target says only rescheduled', () {
      expect(
        StopRescheduleLabel.textFor(_stop(status: StopStatus.rescheduled)),
        'Reprogramada',
      );
    });

    test('an attended new stop of today names the time it came from', () {
      final stop = _stop(
        status: StopStatus.done,
        rescheduledFromStopId: 's-0',
        rescheduledFromAt: DateTime(2026, 11, 30, 10, 15),
      );

      expect(StopRescheduleLabel.textFor(stop), 'Reprogramada desde las 10:15');
    });

    test('an attended new stop without its origin time says only '
        'rescheduled', () {
      expect(
        StopRescheduleLabel.textFor(
          _stop(status: StopStatus.done, rescheduledFromStopId: 's-0'),
        ),
        'Reprogramada',
      );
    });

    test('a plain stop has no label', () {
      expect(StopRescheduleLabel.textFor(_stop()), isNull);
    });

    testWidgets('a plain stop renders nothing', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: StopRescheduleLabel(stop: _stop())),
        ),
      );

      expect(find.textContaining('Reprogramada'), findsNothing);
    });
  });
}
