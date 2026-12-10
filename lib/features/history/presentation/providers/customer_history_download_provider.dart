import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/network/dio_client.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/history/data/remote/customer_history_remote.dart';
import 'package:app/features/history/data/repositories/customer_history_cache.dart';
import 'package:app/features/history/domain/usecases/download_customer_history.usecase.dart';
import 'package:app/features/history/domain/customer_history_failure.dart';
import 'package:app/features/history/domain/models/customer_history_progress.dart';

/// The server's customer history API; the client is built at the first
/// request, so a device without a server set only fails to download.
final customerHistoryRemoteProvider = Provider<CustomerHistoryRemote>(
  (ref) => DioCustomerHistoryRemote(() => ref.read(dioProvider)),
);

final downloadCustomerHistoryUseCaseProvider =
    Provider<DownloadCustomerHistoryUseCase>(
      (ref) => DownloadCustomerHistoryUseCase(
        remote: ref.watch(customerHistoryRemoteProvider),
        cache: CustomerHistoryCache(ref.watch(databaseProvider)),
        transaction: ref.watch(transactionRunnerProvider),
        clock: ref.watch(clockProvider),
      ),
    );

enum CustomerHistoryDownloadPhase {
  /// No download running; the last one, if any, went fine.
  idle,
  downloading,

  /// The last download found no connection.
  offline,

  /// The last download failed; [CustomerHistoryDownload.errorMessage] says
  /// why.
  failed,
}

/// Where the download of a customer's server history stands (S3).
@immutable
class CustomerHistoryDownload {
  const CustomerHistoryDownload({
    this.phase = CustomerHistoryDownloadPhase.idle,
    this.progress,
    this.errorMessage,
  });

  final CustomerHistoryDownloadPhase phase;

  /// How far the history is on the device; null until first read.
  final CustomerHistoryProgress? progress;

  /// Driver-facing copy of the last failure.
  final String? errorMessage;

  bool get isDownloading => phase == CustomerHistoryDownloadPhase.downloading;
  bool get isOffline => phase == CustomerHistoryDownloadPhase.offline;
  bool get hasFailed => phase == CustomerHistoryDownloadPhase.failed;

  /// Whether "Ver más" can bring older records from the server.
  bool get hasOlderPages => progress?.hasOlderPages ?? false;

  /// Whether the server confirmed the device holds its whole history.
  bool get isComplete => progress?.fullyDownloaded ?? false;
}

/// Downloads [customerId]'s server history for the profile's Historial
/// tab: the newest page when it opens, older ones on "Ver más" (S3).
class CustomerHistoryDownloadNotifier
    extends Notifier<CustomerHistoryDownload> {
  CustomerHistoryDownloadNotifier(this.customerId);

  final String customerId;

  /// The last download asked for, repeated by [retry].
  Future<void> Function()? _last;

  @override
  CustomerHistoryDownload build() => const CustomerHistoryDownload();

  /// Downloads the newest page unless it is recent.
  Future<void> open() =>
      _run((sync) => sync.refreshNewest(customerId), retry: open);

  /// Downloads the next older page.
  Future<void> loadOlder() =>
      _run((sync) => sync.downloadOlder(customerId), retry: loadOlder);

  /// Repeats the last download.
  Future<void> retry() => (_last ?? open)();

  Future<void> _run(
    Future<CustomerHistoryProgress> Function(
      DownloadCustomerHistoryUseCase download,
    )
    step, {
    required Future<void> Function() retry,
  }) async {
    if (state.isDownloading) return;
    _last = retry;
    final sync = ref.read(downloadCustomerHistoryUseCaseProvider);
    state = CustomerHistoryDownload(
      phase: CustomerHistoryDownloadPhase.downloading,
      progress: state.progress,
    );
    try {
      final progress = await step(sync);
      if (!ref.mounted) return;
      state = CustomerHistoryDownload(progress: progress);
    } catch (error) {
      final progress = await _storedProgress(sync);
      if (!ref.mounted) return;
      state = error is CustomerHistoryOffline
          ? CustomerHistoryDownload(
              phase: CustomerHistoryDownloadPhase.offline,
              progress: progress,
            )
          : CustomerHistoryDownload(
              phase: CustomerHistoryDownloadPhase.failed,
              progress: progress,
              errorMessage: customerHistoryFailureMessage(error),
            );
    }
  }

  Future<CustomerHistoryProgress?> _storedProgress(
    DownloadCustomerHistoryUseCase sync,
  ) async {
    try {
      return await sync.progress(customerId);
    } catch (_) {
      return state.progress;
    }
  }
}

final customerHistoryDownloadProvider = NotifierProvider.autoDispose
    .family<CustomerHistoryDownloadNotifier, CustomerHistoryDownload, String>(
      CustomerHistoryDownloadNotifier.new,
    );
