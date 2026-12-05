import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/visits/data/repositories/drift_visit.repository.dart';
import 'package:app/features/visits/domain/models/visit.dart';
import 'package:app/features/visits/domain/models/visit_type.dart';
import 'package:app/features/visits/domain/usecases/reopen_visit_outcome.usecase.dart';

/// S3 (#11): a stop closed today as Ausente or Sin pedido turns into a
/// delivered visit when an operation is registered on it.
void main() {
  late AppDatabase db;
  late DriftVisitRepository visits;
  late PendingChangeRepository queue;
  late ReopenVisitOutcome sut;

  final now = DateTime(2026, 12, 5, 15);

  Future<void> outcome(
    int id,
    String code,
    String name, {
    bool reschedule = false,
  }) => db
      .into(db.visitOutcomeTable)
      .insert(
        VisitOutcomeTableCompanion.insert(
          id: drift.Value(id),
          code: drift.Value(code),
          name: name,
          triggersReschedule: drift.Value(reschedule),
        ),
      );

  Future<void> recordVisit({
    String visitId = 'v-1',
    int? outcomeId = 1,
    DateTime? arrivedAt,
    String? notes = 'No atendió',
    VisitType type = VisitType.visit,
  }) => visits.recordVisit(
    Visit(
      visitId: visitId,
      routeStopId: 's-1',
      customerId: 'c-1',
      visitType: type,
      outcomeId: outcomeId,
      arrivedAt: arrivedAt ?? DateTime(2026, 12, 5, 10),
      observations: notes,
    ),
  );

  Future<VisitTableData> row([String visitId = 'v-1']) => (db.select(
    db.visitTable,
  )..where((t) => t.visitId.equals(visitId))).getSingle();

  Future<List<PendingChange>> visitUpdates() async => [
    for (final c in await queue.getPending())
      if (c.entity == PendingEntity.visit && c.action == PendingAction.update)
        c,
  ];

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    visits = DriftVisitRepository(db);
    queue = DriftPendingChangeRepository(db);
    sut = ReopenVisitOutcome(visitRepo: visits, now: () => now);
    await outcome(1, 'absent', 'Ausente');
    await outcome(2, 'refused', 'Sin pedido');
    await outcome(3, 'reschedule', 'Reprogramar', reschedule: true);
  });
  tearDown(() => db.close());

  test('an Ausente visit of today becomes delivered, keeps a trace in its '
      'notes, is stamped and queues one visit update', () async {
    await recordVisit();

    expect(await sut('s-1'), isTrue);

    final visit = await row();
    expect(visit.outcomeId, isNull);
    expect(visit.visitType, VisitType.sale.name);
    expect(visit.observations, 'No atendió · Antes: Ausente');
    expect(visit.lastModifiedDate, now);
    final queued = await visitUpdates();
    expect(queued, hasLength(1));
    expect(queued.single.entityId, 'v-1');
    expect(queued.single.payload!['outcomeId'], isNull);
    expect(queued.single.payload!['modifiedAt'], now.toIso8601String());
  });

  test('a Sin pedido visit without notes gets only the trace', () async {
    await recordVisit(outcomeId: 2, notes: null);

    expect(await sut('s-1'), isTrue);

    final visit = await row();
    expect(visit.outcomeId, isNull);
    expect(visit.observations, 'Antes: Sin pedido');
    expect(await visitUpdates(), hasLength(1));
  });

  test('the latest visit of the stop is the one reopened', () async {
    await recordVisit(visitId: 'v-old', arrivedAt: DateTime(2026, 12, 5, 9));
    await recordVisit(
      visitId: 'v-new',
      outcomeId: 2,
      arrivedAt: DateTime(2026, 12, 5, 11),
    );

    await sut('s-1');

    expect((await row('v-new')).outcomeId, isNull);
    expect((await row('v-old')).outcomeId, 1);
  });

  group('leaves the visit untouched and queues nothing', () {
    Future<void> expectUnchanged({
      required int? outcomeId,
      String? notes = 'No atendió',
    }) async {
      final visit = await row();
      expect(visit.outcomeId, outcomeId);
      expect(visit.observations, notes);
      expect(await visitUpdates(), isEmpty);
    }

    test('a rescheduled visit (Reprogramar)', () async {
      await recordVisit(outcomeId: 3);

      expect(await sut('s-1'), isFalse);

      await expectUnchanged(outcomeId: 3);
    });

    test('a visit of another day', () async {
      await recordVisit(arrivedAt: DateTime(2026, 12, 4, 18));

      expect(await sut('s-1'), isFalse);

      await expectUnchanged(outcomeId: 1);
    });

    test('a visit already delivered', () async {
      await recordVisit(outcomeId: null, type: VisitType.sale);

      expect(await sut('s-1'), isFalse);

      await expectUnchanged(outcomeId: null);
    });

    test('a stop whose visit is still open (no visit recorded)', () async {
      expect(await sut('s-1'), isFalse);
      expect(await sut(null), isFalse);

      expect(await db.select(db.visitTable).get(), isEmpty);
      expect(await visitUpdates(), isEmpty);
    });
  });
}
