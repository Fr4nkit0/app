import 'package:drift/drift.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/services/table_changes.dart';
import 'package:app/features/folders/data/repositories/folders.repository.dart';
import 'package:app/features/folders/domain/models/folder.dart';
import 'package:app/features/payments/data/repositories/customer_account.dart';

/// [FoldersRepository] over the `folder_days` and `folder_entries` cache,
/// joined to the device customers by server id for their profile link,
/// phone, debt and address reference (S13).
///
/// It opens no transaction: the refresh use case replaces the snapshot in
/// one unit of work (ADR 0001).
class DriftFoldersRepository implements FoldersRepository {
  DriftFoldersRepository(this._db) : _account = CustomerAccount(_db);

  final AppDatabase _db;
  final CustomerAccount _account;

  // A sale, a payment or an address edit updates the cards (S13).
  @override
  Stream<FolderSnapshot?> watchSnapshot() => watchTables(_db, [
    _db.folderDayTable,
    _db.folderEntryTable,
    _db.customerTable,
    _account.watchedTable,
    _db.customerAddressTable,
  ]).asyncMap((_) => _snapshot());

  @override
  Future<void> replaceSnapshot(
    List<FolderDay> days, {
    required DateTime fetchedAt,
  }) async {
    await _db.delete(_db.folderEntryTable).go();
    await _db.delete(_db.folderDayTable).go();
    for (final day in days) {
      await _db
          .into(_db.folderDayTable)
          .insert(
            FolderDayTableCompanion.insert(
              dayOfWeek: Value(day.dayOfWeek),
              lastChangeBy: Value(day.lastChange?.by),
              lastChangeSource: Value(day.lastChange?.source),
              lastChangeAt: Value(day.lastChange?.at),
              fetchedAt: fetchedAt,
            ),
          );
      for (final c in day.customers) {
        await _db
            .into(_db.folderEntryTable)
            .insert(
              FolderEntryTableCompanion.insert(
                dayOfWeek: day.dayOfWeek,
                folderOrder: c.order,
                serverCustomerId: c.serverCustomerId,
                placed: c.placed,
                name: c.name,
                street: Value(c.street),
                neighborhood: Value(c.neighborhood),
                windowStart: Value(c.windowStart),
                windowEnd: Value(c.windowEnd),
              ),
            );
      }
    }
  }

  Future<FolderSnapshot?> _snapshot() async {
    final days = await (_db.select(
      _db.folderDayTable,
    )..orderBy([(t) => OrderingTerm.asc(t.dayOfWeek)])).get();
    if (days.isEmpty) return null;
    final entries =
        await (_db.select(_db.folderEntryTable)..orderBy([
              (t) => OrderingTerm.asc(t.dayOfWeek),
              (t) => OrderingTerm.asc(t.folderOrder),
            ]))
            .get();
    final locals = await _localCustomers({
      for (final e in entries) e.serverCustomerId,
    });
    final localIds = [for (final c in locals.values) c.customerId];
    final balances = localIds.isEmpty
        ? const <String, int>{}
        : await _account.balancesOf(localIds);
    final references = await _primaryReferences(localIds);
    int debtOf(String? customerId) => switch (balances[customerId]) {
      final balance? when balance > 0 => balance,
      _ => 0,
    };
    return FolderSnapshot(
      fetchedAt: days.first.fetchedAt,
      days: [
        for (final day in days)
          FolderDay(
            dayOfWeek: day.dayOfWeek,
            lastChange: day.lastChangeAt == null
                ? null
                : FolderLastChange(
                    at: day.lastChangeAt!,
                    by: day.lastChangeBy,
                    source: day.lastChangeSource,
                  ),
            customers: [
              for (final e in entries)
                if (e.dayOfWeek == day.dayOfWeek)
                  FolderCustomer(
                    serverCustomerId: e.serverCustomerId,
                    order: e.folderOrder,
                    placed: e.placed,
                    name: e.name,
                    street: e.street,
                    neighborhood: e.neighborhood,
                    windowStart: e.windowStart,
                    windowEnd: e.windowEnd,
                    localCustomerId: locals[e.serverCustomerId]?.customerId,
                    phone: locals[e.serverCustomerId]?.phone,
                    debtAmount: debtOf(locals[e.serverCustomerId]?.customerId),
                    visualReference:
                        references[locals[e.serverCustomerId]?.customerId],
                  ),
            ],
          ),
      ],
    );
  }

  /// Each customer on the device with one of [serverIds], by server id.
  Future<Map<int, CustomerTableData>> _localCustomers(
    Set<int> serverIds,
  ) async {
    if (serverIds.isEmpty) return const {};
    final rows = await (_db.select(
      _db.customerTable,
    )..where((t) => t.serverId.isIn(serverIds))).get();
    return {for (final r in rows) r.serverId!: r};
  }

  /// The visual reference of the enabled primary address of each of
  /// [customerIds] that has one, the address a Ruta stop falls back to.
  Future<Map<String, String>> _primaryReferences(
    List<String> customerIds,
  ) async {
    if (customerIds.isEmpty) return const {};
    final rows =
        await (_db.select(_db.customerAddressTable)..where(
              (t) =>
                  t.customerId.isIn(customerIds) &
                  t.isPrimary.equals(true) &
                  t.enabled.equals(true),
            ))
            .get();
    return {for (final r in rows) r.customerId: ?r.visualReference};
  }
}
