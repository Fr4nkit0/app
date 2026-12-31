import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/folders/data/repositories/folders.repository.dart';

/// Saves the driver's order of a weekday folder (FT7 S5): the folder shows
/// it at once, offline, and the whole order is queued for the server, in
/// one unit of work.
class ReorderFolderDayUseCase {
  const ReorderFolderDayUseCase({
    required FoldersRepository repository,
    required TransactionRunner transaction,
  }) : _repository = repository,
       _transaction = transaction;

  final FoldersRepository _repository;
  final TransactionRunner _transaction;

  /// [serverCustomerIds] lists the customers of [dayOfWeek]'s folder in the
  /// driver's order; the ones left out keep their place after them.
  Future<void> call(int dayOfWeek, List<int> serverCustomerIds) =>
      _transaction(() => _repository.reorderDay(dayOfWeek, serverCustomerIds));
}
