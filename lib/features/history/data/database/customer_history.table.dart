import 'package:drift/drift.dart';

/// A record of a customer's history downloaded from the server (S3), kept
/// as a read-only cache apart from the operational tables.
///
/// It may hold records of any driver, the office and any day, so nothing
/// but the customer's history list reads it: never today's cash close, the
/// balances, the custody, the stock nor the push queue.
class CustomerHistoryRecordTable extends Table {
  @override
  String get tableName => 'customer_history_records';

  /// `visit`, `sale`, `payment`, `container_movement`, `rental_delivery`
  /// or `balance_correction` (DownloadedRecordKind wire name).
  late final kind = text()();
  late final serverId = integer()();

  /// The id the device that recorded it gave it, when it sent one.
  late final clientUuid = text().nullable()();

  /// Local id of the customer whose history it belongs to.
  late final customerId = text()();

  /// When it happened: the visit's arrival, the sale's or rental
  /// delivery's date, the payment, the movement or the correction.
  late final occurredAt = dateTime()();

  /// The server's JSON of the record, as it came.
  late final payload = text()();

  /// Server id of the visit it was made in.
  late final serverVisitId = integer().nullable()();

  /// Server id of the sale a payment settled or a movement delivered with.
  late final serverSaleId = integer().nullable()();

  /// Server id of the movement a reversal undoes.
  late final reversesServerId = integer().nullable()();

  /// Whether the history lists it: a reversal only undoes another
  /// movement, and only deliveries and returns of containers are listed.
  late final listed = boolean().withDefault(const Constant(true))();

  @override
  Set<Column<Object>> get primaryKey => {kind, serverId};
}

/// How far the server history of a customer was downloaded (S3).
class CustomerHistoryStateTable extends Table {
  @override
  String get tableName => 'customer_history_states';

  late final customerId = text()();

  /// The server's cursor for the next older page, passed back as-is; null
  /// when [fullyDownloaded].
  late final nextBefore = text().nullable()();

  /// Whether every page of the server history is on the device.
  late final fullyDownloaded = boolean().withDefault(const Constant(false))();

  /// When the newest page was last downloaded.
  late final lastFetchedAt = dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {customerId};
}
