import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/folders/data/remote/folders_remote.dart';
import 'package:app/features/folders/data/repositories/folders.repository.dart';

/// Downloads the driver's weekly folders and replaces the cached snapshot
/// with them (S6), in one unit of work. A failed download throws its
/// `FoldersFailure` and a failed write rolls back: either way the cached
/// snapshot stays as it was.
class RefreshFoldersUseCase {
  RefreshFoldersUseCase({
    required FoldersRemote remote,
    required FoldersRepository repository,
    required TransactionRunner transaction,
    required DateTime Function() clock,
  }) : _remote = remote,
       _repository = repository,
       _transaction = transaction,
       _clock = clock;

  final FoldersRemote _remote;
  final FoldersRepository _repository;
  final TransactionRunner _transaction;
  final DateTime Function() _clock;

  Future<void> call() async {
    final days = await _remote.fetch();
    final fetchedAt = _clock();
    await _transaction(
      () => _repository.replaceSnapshot(days, fetchedAt: fetchedAt),
    );
  }
}
