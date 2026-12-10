import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/history/domain/models/customer_history_progress.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/domain/usecases/download_customer_history.usecase.dart';
import 'package:app/features/history/presentation/providers/customer_history_download_provider.dart';
import 'package:app/features/history/presentation/providers/customer_visits_provider.dart';
import 'package:app/features/history/presentation/providers/history_repository_provider.dart';

import '../support/memory_customer_records.dart';

/// The server history download, answering with [progress] and counting
/// the older pages asked for.
class _Download implements DownloadCustomerHistoryUseCase {
  _Download(this.progressAnswer);

  final CustomerHistoryProgress progressAnswer;
  var olderRequests = 0;

  @override
  Future<CustomerHistoryProgress> progress(String customerId) async =>
      progressAnswer;

  @override
  Future<CustomerHistoryProgress> refreshNewest(String customerId) async =>
      progressAnswer;

  @override
  Future<CustomerHistoryProgress> downloadOlder(String customerId) async {
    olderRequests++;
    return progressAnswer;
  }
}

/// [count] visits, one a day back from 9/12, each with a sale and a
/// payment: three records per visit.
List<CustomerRecord> _visits(int count) => [
  for (var i = 0; i < count; i++) ...[
    CustomerRecord(
      id: 'visit-$i',
      type: CustomerRecordType.visit,
      date: DateTime(2026, 12, 9 - i, 10),
      stopId: 'stop-$i',
      outcomeName: 'Entregado',
    ),
    CustomerRecord(
      id: 'sale-$i',
      type: CustomerRecordType.sale,
      date: DateTime(2026, 12, 9 - i, 10, 5),
      amount: 5200,
      visitId: 'stop-$i',
      saleItems: const [
        CustomerRecordItem(productName: 'Bidón 20L', quantity: 1),
      ],
    ),
    CustomerRecord(
      id: 'pay-$i',
      type: CustomerRecordType.payment,
      date: DateTime(2026, 12, 9 - i, 10, 6),
      amount: 5200,
      visitId: 'stop-$i',
    ),
  ],
];

void main() {
  const query = (customerId: 'c-1', currentStopId: 'stop-0');

  ProviderContainer containerFor(
    MemoryCustomerRecords repository, {
    _Download? download,
  }) {
    final container = ProviderContainer.test(
      overrides: [
        historyRepositoryProvider.overrideWithValue(repository),
        downloadCustomerHistoryUseCaseProvider.overrideWithValue(
          download ??
              _Download(const CustomerHistoryProgress(fullyDownloaded: true)),
        ),
      ],
    );
    container.listen(customerVisitsProvider(query), (_, _) {});
    container.listen(customerHistoryDownloadProvider('c-1'), (_, _) {});
    return container;
  }

  Future<CustomerVisitsPage> page(ProviderContainer container) =>
      container.read(customerVisitsProvider(query).future);

  test('the first page holds the 10 newest visits, leaving out the current '
      'stop, and says more are stored', () async {
    final container = containerFor(MemoryCustomerRecords(_visits(25)));

    final first = await page(container);

    expect(first.visits, hasLength(customerVisitsPageSize));
    expect(first.visits.first.stopId, 'stop-1');
    expect(
      [for (final v in first.visits) v.stopId],
      [for (var i = 1; i <= 10; i++) 'stop-$i'],
    );
    expect(first.hasMore, isTrue);
  });

  test('"Ver más" adds a page at a time, widening the records read until '
      'every visit is shown', () async {
    final repository = MemoryCustomerRecords(_visits(25));
    final container = containerFor(repository);
    await page(container);

    container.read(customerVisitsProvider(query).notifier).showMore();
    final second = await page(container);
    expect(second.visits, hasLength(20));
    expect(second.visits.last.stopId, 'stop-20');
    expect(second.visits.last.sales.single.id, 'sale-20');
    expect(second.hasMore, isTrue);
    // 50 records hold only 16 visits: the window grew to hold 21.
    expect(repository.limits.last, greaterThan(customerVisitsRecordsWindow));

    container.read(customerVisitsProvider(query).notifier).showMore();
    final third = await page(container);
    expect(third.visits, hasLength(24));
    expect(third.visits.last.stopId, 'stop-24');
    expect(third.hasMore, isFalse);
  });

  test('once the stored visits run out, "Ver más" downloads the next server '
      'page when there is one', () async {
    final download = _Download(
      CustomerHistoryProgress(
        lastFetchedAt: DateTime(2026, 12, 10, 8),
        nextBefore: '2026-11-01T00:00:00Z',
      ),
    );
    final container = containerFor(
      MemoryCustomerRecords(_visits(4)),
      download: download,
    );
    await container
        .read(customerHistoryDownloadProvider('c-1').notifier)
        .open();
    final first = await page(container);
    expect(first.visits, hasLength(3));
    expect(first.hasMore, isFalse);
    expect(
      container.read(customerHistoryDownloadProvider('c-1')).hasOlderPages,
      isTrue,
    );

    container.read(customerVisitsProvider(query).notifier).showMore();
    await Future<void>.delayed(Duration.zero);

    expect(download.olderRequests, 1);
  });

  test('with every page on the device, "Ver más" downloads nothing', () async {
    final download = _Download(
      const CustomerHistoryProgress(fullyDownloaded: true),
    );
    final container = containerFor(
      MemoryCustomerRecords(_visits(4)),
      download: download,
    );
    await container
        .read(customerHistoryDownloadProvider('c-1').notifier)
        .open();
    await page(container);

    container.read(customerVisitsProvider(query).notifier).showMore();
    await Future<void>.delayed(Duration.zero);

    expect(download.olderRequests, 0);
  });
}
