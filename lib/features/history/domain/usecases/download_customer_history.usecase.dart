import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/history/data/remote/customer_history_remote.dart';
import 'package:app/features/history/data/repositories/customer_history_cache.dart';
import 'package:app/features/history/domain/models/customer_history_progress.dart';

/// Downloads a customer's server history into the read-only cache (S3), a
/// page at a time: the newest one, then older ones on demand. Each page is
/// stored with its progress in one unit of work.
class DownloadCustomerHistoryUseCase {
  DownloadCustomerHistoryUseCase({
    required CustomerHistoryRemote remote,
    required CustomerHistoryCache cache,
    required TransactionRunner transaction,
    required DateTime Function() clock,
  }) : _remote = remote,
       _cache = cache,
       _transaction = transaction,
       _clock = clock;

  final CustomerHistoryRemote _remote;
  final CustomerHistoryCache _cache;
  final TransactionRunner _transaction;
  final DateTime Function() _clock;

  /// How long a downloaded newest page is recent enough not to download it
  /// again when the profile opens.
  static const freshFor = Duration(minutes: 5);

  /// A customer the server does not know yet (created on the device and not
  /// sent) has no server history: nothing is left to download.
  static const _notOnServer = CustomerHistoryProgress(fullyDownloaded: true);

  /// How far [customerId]'s history is on the device.
  Future<CustomerHistoryProgress> progress(String customerId) async =>
      await _cache.serverCustomerId(customerId) == null
      ? _notOnServer
      : await _cache.progress(customerId);

  /// Downloads the newest page of [customerId]'s history unless it was
  /// downloaded less than [freshFor] ago. The first download takes the
  /// page's cursor; a later one only refreshes the newest records and keeps
  /// how far older pages went. Throws a `CustomerHistoryFailure`.
  Future<CustomerHistoryProgress> refreshNewest(String customerId) async {
    final serverId = await _cache.serverCustomerId(customerId);
    if (serverId == null) return _notOnServer;
    final current = await _cache.progress(customerId);
    if (current.isFresh(_clock(), freshFor)) return current;
    final page = await _remote.fetchPage(serverId);
    final fetchedAt = _clock();
    final next = current.downloaded
        ? CustomerHistoryProgress(
            lastFetchedAt: fetchedAt,
            nextBefore: current.nextBefore,
            fullyDownloaded: current.fullyDownloaded,
          )
        : CustomerHistoryProgress(
            lastFetchedAt: fetchedAt,
            nextBefore: page.nextBefore,
            fullyDownloaded: page.nextBefore == null,
          );
    return _store(customerId, page, next);
  }

  /// Downloads the next older page of [customerId]'s history, when the
  /// server has one, and moves the cursor to the page after it; a page
  /// without a next cursor completes the history. Throws a
  /// `CustomerHistoryFailure`.
  Future<CustomerHistoryProgress> downloadOlder(String customerId) async {
    final serverId = await _cache.serverCustomerId(customerId);
    if (serverId == null) return _notOnServer;
    final current = await _cache.progress(customerId);
    if (!current.downloaded) return refreshNewest(customerId);
    final before = current.nextBefore;
    if (before == null || current.fullyDownloaded) return current;
    final page = await _remote.fetchPage(serverId, before: before);
    return _store(
      customerId,
      page,
      CustomerHistoryProgress(
        lastFetchedAt: current.lastFetchedAt,
        nextBefore: page.nextBefore,
        fullyDownloaded: page.nextBefore == null,
      ),
    );
  }

  Future<CustomerHistoryProgress> _store(
    String customerId,
    CustomerHistoryPage page,
    CustomerHistoryProgress progress,
  ) => _transaction(() async {
    await _cache.storeRecords(customerId, page.records);
    await _cache.saveProgress(customerId, progress);
    return _cache.progress(customerId);
  });
}
