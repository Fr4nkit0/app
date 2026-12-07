import 'package:drift/drift.dart';

class PendingChangeTable extends Table {
  @override
  String get tableName => 'pending_changes';

  // Autoincrement keeps strict creation order even within the same second.
  late final pendingChangeId = integer().autoIncrement()();
  late final entity = text()();
  late final entityId = text()();
  late final action = text()();
  late final payload = text().nullable()();
  late final status = text().withDefault(const Constant('pending'))();
  late final rejectionReason = text().nullable()();
  // Consecutive answers saying a reference of the change is unknown to the
  // server yet; the change is rejected for good at the cap (S5).
  late final referenceRetries = integer().withDefault(const Constant(0))();
  late final createdAt = dateTime().withDefault(currentDateAndTime)();
  late final lastModifiedDate = dateTime().withDefault(currentDateAndTime)();
}
