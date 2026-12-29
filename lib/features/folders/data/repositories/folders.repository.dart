import 'package:app/features/folders/domain/models/folder.dart';

/// The weekly folders kept on the device for offline use (S6).
abstract class FoldersRepository {
  /// The last downloaded snapshot, each customer linked to its local id;
  /// null before the first download. Emits again after a new snapshot or
  /// when a folder customer reaches the device.
  Stream<FolderSnapshot?> watchSnapshot();

  /// Replaces the stored snapshot with [days], downloaded at [fetchedAt]:
  /// every previous day and customer goes, nothing is merged, except the
  /// driver's order of a day the server has not accepted yet (FT7 S5),
  /// which is laid again over the downloaded day, as an unsent route
  /// reorder keeps its stops. The caller runs it in one unit of work, so a
  /// failure leaves the previous snapshot whole.
  Future<void> replaceSnapshot(
    List<FolderDay> days, {
    required DateTime fetchedAt,
  });

  /// Puts the customers of [dayOfWeek]'s folder in the driver's order
  /// (FT7 S5): [serverCustomerIds] first, in that order, numbered 1..n; a
  /// customer of the day left out keeps its relative order after them. The
  /// whole order is queued for the server. The caller runs it in one unit
  /// of work, so the order and its queue entry land together.
  Future<void> reorderDay(int dayOfWeek, List<int> serverCustomerIds);
}
