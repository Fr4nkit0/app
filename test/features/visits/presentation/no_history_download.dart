import 'package:app/features/history/domain/models/customer_history_progress.dart';
import 'package:app/features/history/domain/usecases/download_customer_history.usecase.dart';
import 'package:app/features/history/presentation/providers/customer_history_download_provider.dart';

/// A server with no more history for any customer, for screens that show
/// VISITA ANTERIOR (S10) and do not test its download: the device's
/// records stand and nothing reaches the network or the real database.
final noHistoryDownload = downloadCustomerHistoryUseCaseProvider
    .overrideWithValue(_NoHistoryDownload());

class _NoHistoryDownload implements DownloadCustomerHistoryUseCase {
  static const _complete = CustomerHistoryProgress(fullyDownloaded: true);

  @override
  Future<CustomerHistoryProgress> progress(String customerId) async =>
      _complete;

  @override
  Future<CustomerHistoryProgress> refreshNewest(String customerId) async =>
      _complete;

  @override
  Future<CustomerHistoryProgress> downloadOlder(String customerId) async =>
      _complete;
}
