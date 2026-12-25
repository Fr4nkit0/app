import 'package:app/features/folders/domain/models/folder.dart';

/// The weekly folders kept on the device for offline use (S6).
abstract class FoldersRepository {
  /// The last downloaded snapshot, each customer linked to its local id;
  /// null before the first download. Emits again after a new snapshot or
  /// when a folder customer reaches the device.
  Stream<FolderSnapshot?> watchSnapshot();

  /// Replaces the stored snapshot with [days], downloaded at [fetchedAt]:
  /// every previous day and customer goes, nothing is merged. The caller
  /// runs it in one unit of work, so a failure leaves the previous snapshot
  /// whole.
  Future<void> replaceSnapshot(
    List<FolderDay> days, {
    required DateTime fetchedAt,
  });
}
