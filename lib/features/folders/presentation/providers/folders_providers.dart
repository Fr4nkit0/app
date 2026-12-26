import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/network/dio_client.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/folders/data/remote/folders_remote.dart';
import 'package:app/features/folders/data/repositories/drift.folders.repository.dart';
import 'package:app/features/folders/data/repositories/folders.repository.dart';
import 'package:app/features/folders/domain/models/folder.dart';
import 'package:app/features/folders/domain/usecases/refresh_folders.usecase.dart';
import 'package:app/features/folders/domain/usecases/reorder_folder_day.usecase.dart';

/// The server's folders API; the client is built at the first request, so
/// a device without a server set only fails to download.
final foldersRemoteProvider = Provider<FoldersRemote>(
  (ref) => DioFoldersRemote(() => ref.read(dioProvider)),
);

final foldersRepositoryProvider = Provider<FoldersRepository>(
  (ref) => DriftFoldersRepository(ref.watch(databaseProvider)),
);

final refreshFoldersUseCaseProvider = Provider<RefreshFoldersUseCase>(
  (ref) => RefreshFoldersUseCase(
    remote: ref.watch(foldersRemoteProvider),
    repository: ref.watch(foldersRepositoryProvider),
    transaction: ref.watch(transactionRunnerProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// Saves the driver's order of a weekday folder (FT7 S5).
final reorderFolderDayUseCaseProvider = Provider<ReorderFolderDayUseCase>(
  (ref) => ReorderFolderDayUseCase(
    repository: ref.watch(foldersRepositoryProvider),
    transaction: ref.watch(transactionRunnerProvider),
  ),
);

/// The cached weekly folders; null before the first download.
final folderSnapshotProvider = StreamProvider.autoDispose<FolderSnapshot?>(
  (ref) => ref.watch(foldersRepositoryProvider).watchSnapshot(),
);

/// The last download of the folders: loading while it runs, the failure
/// when it did not land. The cached snapshot is never touched by a failure.
class FoldersRefreshNotifier extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  /// Downloads the folders unless a download is already running.
  Future<void> refresh() async {
    if (state.isLoading) return;
    state = const AsyncLoading();
    final result = await AsyncValue.guard(
      () => ref.read(refreshFoldersUseCaseProvider)(),
    );
    if (!ref.mounted) return;
    state = result;
  }
}

final foldersRefreshProvider =
    NotifierProvider.autoDispose<FoldersRefreshNotifier, AsyncValue<void>>(
      FoldersRefreshNotifier.new,
    );
