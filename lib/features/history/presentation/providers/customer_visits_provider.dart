import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/features/history/data/repositories/history.repository.dart';
import 'package:app/features/history/domain/previous_visit.dart';
import 'package:app/features/history/presentation/providers/customer_history_download_provider.dart';
import 'package:app/features/history/presentation/providers/history_repository_provider.dart';

/// How many visits the profile's Visita tab shows per page (S13).
const customerVisitsPageSize = 10;

/// How many of a customer's newest records are read first to group them
/// into visits; the window doubles while it holds too few visits.
const customerVisitsRecordsWindow = 50;

typedef CustomerVisitsQuery = ({String customerId, String? currentStopId});

/// A page of a customer's visits, newest first (S13).
@immutable
class CustomerVisitsPage {
  const CustomerVisitsPage({required this.visits, required this.hasMore});

  final List<PreviousVisit> visits;

  /// Whether the device (local records plus the downloaded history) holds
  /// visits older than [visits]; when it does not, older ones may still be
  /// on the server ([CustomerHistoryDownload.hasOlderPages]).
  final bool hasMore;
}

/// Every visit of [CustomerVisitsQuery.customerId] (local records plus the
/// downloaded server history, through the history merge), newest first,
/// leaving out [CustomerVisitsQuery.currentStopId] (today's still-pending
/// stop), a page at a time (S13).
class CustomerVisitsNotifier extends StreamNotifier<CustomerVisitsPage> {
  CustomerVisitsNotifier(this.query);

  final CustomerVisitsQuery query;

  /// How many visits are shown; grows a page per [showMore].
  int _visitCount = customerVisitsPageSize;

  /// How many records are read; kept between pages so a page does not
  /// start again from the first window.
  int _recordsLimit = customerVisitsRecordsWindow;

  @override
  Stream<CustomerVisitsPage> build() =>
      _pages(ref.watch(historyRepositoryProvider), _visitCount);

  /// Shows the next page. Once the device has no older visit, downloads the
  /// next page of the server history when there is one, like Historial.
  void showMore() {
    final storedMore = state.value?.hasMore ?? false;
    final downloadProvider = customerHistoryDownloadProvider(query.customerId);
    final download = ref.read(downloadProvider);
    final moreOnServer = download.hasOlderPages && !download.isDownloading;
    if (!storedMore && !moreOnServer) return;
    _visitCount += customerVisitsPageSize;
    ref.invalidateSelf();
    if (!storedMore) unawaited(ref.read(downloadProvider.notifier).loadOlder());
  }

  /// Watches the newest records, widening the window while it holds no more
  /// than [visitCount] visits and older records exist: the oldest visit of
  /// a window may be cut, so one more than shown is read.
  Stream<CustomerVisitsPage> _pages(
    HistoryRepository repository,
    int visitCount,
  ) async* {
    while (true) {
      final limit = _recordsLimit;
      final records = StreamIterator(
        repository.watchCustomerRecords(query.customerId, limit: limit + 1),
      );
      var widen = false;
      try {
        while (await records.moveNext()) {
          final storedMore = records.current.length > limit;
          final visits = visitsOf(
            records.current.take(limit),
            excludeStopId: query.currentStopId,
          );
          if (storedMore && visits.length <= visitCount) {
            widen = true;
            break;
          }
          yield CustomerVisitsPage(
            visits: visits.take(visitCount).toList(),
            hasMore: storedMore || visits.length > visitCount,
          );
        }
      } finally {
        await records.cancel();
      }
      if (!widen) return;
      _recordsLimit = limit * 2;
    }
  }
}

final customerVisitsProvider = StreamNotifierProvider.autoDispose
    .family<CustomerVisitsNotifier, CustomerVisitsPage, CustomerVisitsQuery>(
      CustomerVisitsNotifier.new,
    );
