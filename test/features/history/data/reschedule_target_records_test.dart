import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/history/data/repositories/history.repository.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/domain/models/reschedule_target.dart';

import 'drift_customer_records_test.dart' show seedBootstrappedRecords;

/// A visit of cus-1 at stop-2 (route of 30/10) whose outcome rescheduled it.
Future<void> _seedRescheduledVisit(AppDatabase db) async {
  await db
      .into(db.visitOutcomeTable)
      .insert(
        VisitOutcomeTableCompanion.insert(
          id: const Value(2),
          code: const Value('reschedule'),
          name: 'Reprogramar',
          triggersReschedule: const Value(true),
        ),
      );
  await db
      .into(db.routeStopTable)
      .insert(
        RouteStopTableCompanion.insert(
          routeStopId: const Value('stop-2'),
          routeId: 'r-1',
          customerId: 'cus-1',
          sequence: 2,
          scheduledAt: DateTime(2026, 10, 30, 10),
          status: const Value('rescheduled'),
        ),
      );
  await db
      .into(db.visitTable)
      .insert(
        VisitTableCompanion.insert(
          visitId: const Value('visit-2'),
          routeStopId: 'stop-2',
          customerId: 'cus-1',
          visitType: 'visit',
          outcomeId: const Value(2),
          arrived_at: DateTime(2026, 10, 30, 10),
        ),
      );
}

Future<void> _scheduleVisit(
  AppDatabase db, {
  required DateTime date,
  String? time,
  bool enabled = true,
}) => db
    .into(db.scheduledVisitTable)
    .insert(
      ScheduledVisitTableCompanion.insert(
        rescheduledFromStopId: 'stop-2',
        date: date,
        scheduledTime: Value(time),
        enabled: Value(enabled),
      ),
    );

void main() {
  late AppDatabase db;
  late DriftHistoryRepository sut;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    sut = DriftHistoryRepository(db);
    await seedBootstrappedRecords(db);
    await _seedRescheduledVisit(db);
  });

  tearDown(() => db.close());

  Future<CustomerRecord> rescheduledVisit() async =>
      (await sut.watchCustomerRecords('cus-1').first).singleWhere(
        (r) => r.id == 'visit-2',
      );

  test('a visit rescheduled later the same day carries the time of the '
      'stop the reschedule added (S2)', () async {
    await db
        .into(db.routeStopTable)
        .insert(
          RouteStopTableCompanion.insert(
            routeStopId: const Value('stop-3'),
            routeId: 'r-1',
            customerId: 'cus-1',
            sequence: 3,
            scheduledAt: DateTime(2026, 10, 30, 16, 30),
            scheduledTime: const Value('16:30:00'),
            rescheduledFromStopId: const Value('stop-2'),
          ),
        );

    expect(
      (await rescheduledVisit()).rescheduledTo,
      RescheduleTarget(DateTime(2026, 10, 30, 16, 30), hasTime: true),
    );
  });

  test('a visit rescheduled to another day carries that day and its time '
      '(S2)', () async {
    await _scheduleVisit(db, date: DateTime(2026, 11, 2), time: '10:00:00');

    expect(
      (await rescheduledVisit()).rescheduledTo,
      RescheduleTarget(DateTime(2026, 11, 2, 10), hasTime: true),
    );
  });

  test('a visit rescheduled to another day without a time carries only the '
      'day (S2)', () async {
    await _scheduleVisit(db, date: DateTime(2026, 11, 2));

    expect(
      (await rescheduledVisit()).rescheduledTo,
      RescheduleTarget(DateTime(2026, 11, 2)),
    );
  });

  test('a disabled scheduled visit is not a target, and with none the '
      'visit carries no target (S2)', () async {
    await _scheduleVisit(db, date: DateTime(2026, 11, 2), enabled: false);

    expect((await rescheduledVisit()).rescheduledTo, isNull);
  });

  test('a visit that did not reschedule carries no target', () async {
    final delivered = (await sut.watchCustomerRecords('cus-1').first)
        .singleWhere((r) => r.id == 'visit-19');

    expect(delivered.rescheduledTo, isNull);
  });

  test('emits the target once the reschedule to another day is stored '
      '(S2)', () async {
    final emitted = sut
        .watchCustomerRecords('cus-1')
        .map((rs) => rs.singleWhere((r) => r.id == 'visit-2').rescheduledTo)
        .take(2)
        .toList();
    await pumpEventQueue();

    await _scheduleVisit(db, date: DateTime(2026, 11, 2), time: '10:00:00');

    expect(await emitted, [
      null,
      RescheduleTarget(DateTime(2026, 11, 2, 10), hasTime: true),
    ]);
  });
}
