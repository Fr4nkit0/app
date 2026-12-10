import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';

import 'package:app/features/history/data/repositories/history.repository.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/domain/models/history_entry.dart';
import 'package:app/features/history/domain/models/history_entry_type.dart';
import 'package:app/features/history/domain/models/history_filter.dart';
import 'package:app/features/history/presentation/providers/history_repository_provider.dart';
import 'package:app/features/history/presentation/providers/last_visit_provider.dart';
import 'package:app/features/history/presentation/providers/previous_visit_provider.dart';

/// Customer records from memory, remembering what was asked for.
class _RecordsRepository implements HistoryRepository {
  _RecordsRepository(this.records);

  final List<CustomerRecord> records;
  final requests = <(String, int?)>[];

  @override
  Stream<List<CustomerRecord>> watchCustomerRecords(
    String customerId, {
    int? limit,
  }) {
    requests.add((customerId, limit));
    return Stream.value(records);
  }

  @override
  Stream<List<HistoryEntry>> watchHistory({
    HistoryFilter filter = const HistoryFilter(),
    int? limit,
  }) => throw UnimplementedError();

  @override
  Stream<Map<HistoryEntryType, int>> watchCountsByType({
    required DateTime Function() since,
  }) => throw UnimplementedError();
}

void main() {
  test('reads the customer records from the history and gives the visit '
      'before the current stop, with its records', () async {
    final repository = _RecordsRepository([
      CustomerRecord(
        id: 'visit-9',
        type: CustomerRecordType.visit,
        date: DateTime(2026, 12, 9, 10),
        stopId: 'stop-9',
      ),
      CustomerRecord(
        id: 'pay-5',
        type: CustomerRecordType.payment,
        date: DateTime(2026, 12, 2, 10, 5),
        amount: 2000,
        visitId: 'stop-2',
      ),
      CustomerRecord(
        id: 'visit-2',
        type: CustomerRecordType.visit,
        date: DateTime(2026, 12, 2, 10),
        stopId: 'stop-2',
        outcomeName: 'Sin pedido',
      ),
    ]);
    final container = ProviderContainer(
      overrides: [historyRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    const query = (customerId: 'c-1', currentStopId: 'stop-9');
    final sub = container.listen(previousVisitProvider(query), (_, _) {});
    addTearDown(sub.close);

    final previous = await container.read(previousVisitProvider(query).future);

    expect(repository.requests, [('c-1', previousVisitRecordsWindow)]);
    expect(previous!.stopId, 'stop-2');
    expect(previous.outcomeName, 'Sin pedido');
    expect(previous.payments.single.id, 'pay-5');
  });

  test('gives null when the customer has no earlier visit', () async {
    final container = ProviderContainer(
      overrides: [
        historyRepositoryProvider.overrideWithValue(_RecordsRepository([])),
      ],
    );
    addTearDown(container.dispose);
    const query = (customerId: 'c-1', currentStopId: 'stop-9');
    final sub = container.listen(previousVisitProvider(query), (_, _) {});
    addTearDown(sub.close);

    expect(await container.read(previousVisitProvider(query).future), isNull);
  });

  test("today's visits, like the original of a same-day reschedule, do not "
      "hide the previous day's visit (S13)", () async {
    final repository = _RecordsRepository([
      CustomerRecord(
        id: 'visit-10',
        type: CustomerRecordType.visit,
        date: DateTime(2026, 12, 10, 9),
        stopId: 'stop-original',
        outcomeName: 'Reprogramar',
        outcomeCode: 'reschedule',
        outcomeTriggersReschedule: true,
      ),
      CustomerRecord(
        id: 'visit-7',
        type: CustomerRecordType.visit,
        date: DateTime(2026, 12, 7, 11),
        stopId: 'stop-7',
        outcomeName: 'Ausente',
      ),
    ]);
    final container = ProviderContainer.test(
      overrides: [
        historyRepositoryProvider.overrideWithValue(repository),
        clockProvider.overrideWithValue(() => DateTime(2026, 12, 10, 12)),
      ],
    );
    const query = (customerId: 'c-1', currentStopId: 'stop-new');
    container.listen(previousVisitProvider(query), (_, _) {});
    container.listen(lastVisitProvider(query), (_, _) {});

    final previous = await container.read(previousVisitProvider(query).future);
    final last = await container.read(lastVisitProvider(query).future);

    expect(previous!.stopId, 'stop-7');
    expect(last!.date, DateTime(2026, 12, 7, 11));
  });
}
