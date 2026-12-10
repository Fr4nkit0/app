import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/history/data/remote/customer_history_remote.dart';
import 'package:app/features/history/domain/models/customer_history_progress.dart';

/// The downloaded server history of the customers (S3): a read-only cache
/// apart from the operational tables, so its records (any driver's, any
/// day's) never reach the cash close, the balances, the custody, the stock
/// nor the push queue. Only the customer history reads it.
///
/// It opens no transaction: the download use case writes a page and its
/// progress in one unit of work (ADR 0001).
class CustomerHistoryCache {
  CustomerHistoryCache(this._db);

  final AppDatabase _db;

  /// The server id of [customerId]; null while the server does not know
  /// the customer (created on the device and not sent yet).
  Future<int?> serverCustomerId(String customerId) async =>
      (await (_db.select(
            _db.customerTable,
          )..where((t) => t.customerId.equals(customerId))).getSingleOrNull())
          ?.serverId;

  /// How far [customerId]'s history was downloaded.
  Future<CustomerHistoryProgress> progress(String customerId) async {
    final row = await (_db.select(
      _db.customerHistoryStateTable,
    )..where((t) => t.customerId.equals(customerId))).getSingleOrNull();
    return row == null
        ? CustomerHistoryProgress.none
        : CustomerHistoryProgress(
            lastFetchedAt: row.lastFetchedAt,
            nextBefore: row.nextBefore,
            fullyDownloaded: row.fullyDownloaded,
          );
  }

  /// Records how far [customerId]'s history was downloaded.
  Future<void> saveProgress(
    String customerId,
    CustomerHistoryProgress progress,
  ) => _db
      .into(_db.customerHistoryStateTable)
      .insertOnConflictUpdate(
        CustomerHistoryStateTableCompanion.insert(
          customerId: customerId,
          nextBefore: Value(progress.nextBefore),
          fullyDownloaded: Value(progress.fullyDownloaded),
          lastFetchedAt: Value(progress.lastFetchedAt),
        ),
      );

  /// Stores downloaded [records] of [customerId]; a record downloaded again
  /// (a tie at a page's edge, a refresh) replaces its previous copy.
  Future<void> storeRecords(
    String customerId,
    List<DownloadedRecord> records,
  ) => _db.batch((batch) {
    batch.insertAllOnConflictUpdate(_db.customerHistoryRecordTable, [
      for (final r in records)
        CustomerHistoryRecordTableCompanion.insert(
          kind: r.kind.wireName,
          serverId: r.serverId,
          clientUuid: Value(r.clientUuid),
          customerId: customerId,
          occurredAt: r.occurredAt,
          payload: jsonEncode(r.payload),
          serverVisitId: Value(r.serverVisitId),
          serverSaleId: Value(r.serverSaleId),
          reversesServerId: Value(r.reversesServerId),
          listed: Value(r.listed),
        ),
    ]);
  });
}
