import 'package:drift/drift.dart';

import '../../../core/services/database.helper.dart';
import '../domain/models/pending_change.dart';
import 'pull_applier.dart';

/// Rental subscriptions, matched by server id. A subscription the driver
/// ended and the server has not received yet keeps its local ending.
class CustomerRentalApplier implements PullApplier {
  CustomerRentalApplier(this._db);

  final AppDatabase _db;

  @override
  Future<void> applyChanges(
    Map<String, List<Json>> rows,
    PullContext context,
  ) async {
    final rentals = rows['customer_rentals'] ?? const <Json>[];
    if (rentals.isEmpty) return;
    final ending = await _unsentEndings();
    for (final r in rentals) {
      final customerId = await context.ids.customer(r['customer_id'] as int?);
      if (customerId == null) continue;
      await _store(customerId, r, context, ending);
    }
  }

  /// Replaces the subscriptions of [customerId], stored locally, with the
  /// ones the bootstrap nests in the customer (active and ended); one it no
  /// longer lists goes, unless its ending waits to be sent. Absent
  /// ([rentals] null, an older server) changes nothing.
  Future<void> replaceForCustomer(
    String customerId,
    List<Json>? rentals,
    PullContext context,
  ) async {
    if (rentals == null) return;
    final ending = await _unsentEndings();
    final kept = <String>{...ending};
    for (final r in rentals) {
      final id = await _store(customerId, r, context, ending);
      if (id != null) kept.add(id);
    }
    await (_db.delete(_db.customerRentalTable)..where(
          (t) => t.customerId.equals(customerId) & t.rentalId.isNotIn(kept),
        ))
        .go();
  }

  Future<String?> _store(
    String customerId,
    Json r,
    PullContext context,
    Set<String> ending,
  ) async {
    final serverId = r['id'] as int;
    final productId = await context.ids.product(r['product_id'] as int?);
    if (productId == null) return null;
    final existing = await (_db.select(
      _db.customerRentalTable,
    )..where((t) => t.serverId.equals(serverId))).getSingleOrNull();
    final keepsEnding =
        existing != null && ending.contains(existing.rentalId);
    final fields = CustomerRentalTableCompanion(
      customerId: Value(customerId),
      productId: Value(productId),
      // Null while the admin has not set the charge day.
      startedOn: Value(_day(r['started_on'])),
      nextChargeOn: keepsEnding
          ? const Value.absent()
          : Value(_day(r['next_charge_on'])),
      activatedAt: r.containsKey('activated_at')
          ? Value(_time(r['activated_at']))
          : const Value.absent(),
      endedAt: keepsEnding || !r.containsKey('ended_at')
          ? const Value.absent()
          : Value(_time(r['ended_at'])),
      endReason: keepsEnding || !r.containsKey('end_reason')
          ? const Value.absent()
          : Value(r['end_reason'] as String?),
      enabled: keepsEnding ? const Value.absent() : enabledOf(r),
      serverId: Value(serverId),
    );
    if (existing == null) {
      return (await _db
              .into(_db.customerRentalTable)
              .insertReturning(fields))
          .rentalId;
    }
    await (_db.update(
      _db.customerRentalTable,
    )..where((t) => t.rentalId.equals(existing.rentalId))).write(fields);
    return existing.rentalId;
  }

  /// Local subscriptions with an ending not sent yet.
  Future<Set<String>> _unsentEndings() async => {
    for (final c
        in await (_db.select(_db.pendingChangeTable)..where(
              (t) =>
                  t.entity.equals(PendingEntity.customerRentalEnding.wireName) &
                  t.status.equals(PendingStatus.pending.wireName),
            ))
            .get())
      c.entityId,
  };

  /// The day of a server date, which may come as a full timestamp.
  static String? _day(Object? v) => v == null ? null : '$v'.substring(0, 10);

  static DateTime? _time(Object? v) =>
      v == null ? null : DateTime.parse(v as String).toUtc();
}
