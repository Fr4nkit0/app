import 'package:drift/drift.dart';

/// One weekday of the last downloaded folders snapshot (S6): a read-only
/// cache of GET /sync/folders, replaced whole on every download.
class FolderDayTable extends Table {
  @override
  String get tableName => 'folder_days';

  /// 1 (Monday) to 6 (Saturday).
  late final dayOfWeek = integer()();

  /// Who last changed the day's order, from where (`app`, `web`) and when;
  /// null when the server reports no change.
  late final lastChangeBy = text().nullable()();
  late final lastChangeSource = text().nullable()();
  late final lastChangeAt = dateTime().nullable()();

  /// When the device downloaded the snapshot; the same on every day.
  late final fetchedAt = dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {dayOfWeek};
}

/// One customer of a weekday folder, at its place in the server's order.
class FolderEntryTable extends Table {
  @override
  String get tableName => 'folder_entries';

  late final dayOfWeek = integer()();

  /// The server's `order`, 1..n: the display order of the day.
  late final folderOrder = integer()();

  /// The customer's server id; linked to `customers.server_id` when read.
  late final serverCustomerId = integer()();

  late final placed = boolean()();
  late final name = text()();
  late final street = text().nullable()();
  late final neighborhood = text().nullable()();

  /// "HH:MM".
  late final windowStart = text().nullable()();
  late final windowEnd = text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {dayOfWeek, folderOrder};
}
