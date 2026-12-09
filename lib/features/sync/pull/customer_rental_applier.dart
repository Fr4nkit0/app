import 'package:drift/drift.dart';

import '../../../core/services/database.helper.dart';
import '../../rentals/data/repositories/drift_rental.repository.dart';
import '../../rentals/domain/models/customer_rental.dart';
import '../domain/models/pending_change.dart';
import 'pull_applier.dart';

/// Rental subscriptions, matched by server id, with their fee, charge day
/// and last charges (S17 c; amounts are decimal strings, stored as whole
/// pesos). A subscription the driver ended and the server has not received
/// yet keeps its local ending; one whose charge day waits to be sent keeps
/// its local charge day; one started on the device and not sent yet stays.
/// Each brings how many dispensers it covers (`quantity`, S15; 1 from an
/// older server) and the fee of one (`unit_fee`); `fee` is the whole
/// monthly fee. One whose quantity change waits to be sent keeps its local
/// quantity and fee.
///
/// With [prepayments] (RENTAL_PREPAYMENTS, S6, #7) each also brings its
/// `prepaid_periods`, `paid_until` and `next_due_on`, left as they are when
/// absent; off, they are ignored even when the server sends them.
class CustomerRentalApplier implements PullApplier {
  CustomerRentalApplier(this._db, {this.prepayments = false});

  final AppDatabase _db;

  /// Whether the rental's prepaid periods and dates are stored.
  final bool prepayments;

  @override
  Future<void> applyChanges(
    Map<String, List<Json>> rows,
    PullContext context,
  ) async {
    final rentals = rows['customer_rentals'] ?? const <Json>[];
    if (rentals.isEmpty) return;
    final unsent = await _unsent();
    for (final r in rentals) {
      final customerId = await context.ids.customer(r['customer_id'] as int?);
      if (customerId == null) continue;
      await _store(customerId, r, context, unsent);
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
    final unsent = await _unsent();
    final kept = <String>{...unsent.endings, ...unsent.starts};
    for (final r in rentals) {
      final id = await _store(customerId, r, context, unsent);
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
    _Unsent unsent,
  ) async {
    final serverId = r['id'] as int;
    final productId = await context.ids.product(r['product_id'] as int?);
    if (productId == null) return null;
    final existing = await (_db.select(
      _db.customerRentalTable,
    )..where((t) => t.serverId.equals(serverId))).getSingleOrNull();
    final keepsEnding =
        existing != null && unsent.endings.contains(existing.rentalId);
    final keepsSchedule =
        existing != null && unsent.schedules.contains(existing.rentalId);
    final keepsQuantity =
        existing != null && unsent.quantities.contains(existing.rentalId);
    final fields = CustomerRentalTableCompanion(
      customerId: Value(customerId),
      productId: Value(productId),
      // Null while the admin has not set the charge day.
      startedOn: Value(_day(r['started_on'])),
      nextChargeOn: keepsEnding || keepsSchedule
          ? const Value.absent()
          : Value(_day(r['next_charge_on'])),
      // Absent from a server without them: left as they are. A quantity
      // change not sent yet keeps the fee it showed too.
      fee: !keepsQuantity && r.containsKey('fee')
          ? Value(r['fee'] == null ? null : toPesos(r['fee']))
          : const Value.absent(),
      // Absent from a server without them (S15): a new rental covers 1.
      quantity: keepsQuantity || r['quantity'] is! int
          ? const Value.absent()
          : Value(r['quantity'] as int),
      unitFee: r.containsKey('unit_fee')
          ? Value(r['unit_fee'] == null ? null : toPesos(r['unit_fee']))
          : const Value.absent(),
      chargeDay: keepsSchedule || !r.containsKey('charge_day')
          ? const Value.absent()
          : Value(r['charge_day'] as int?),
      lastCharges: r.containsKey('last_charges')
          ? Value(_charges(r['last_charges']))
          : const Value.absent(),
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
      prepaidPeriods: prepayments && r.containsKey('prepaid_periods')
          ? Value(r['prepaid_periods'] as int?)
          : const Value.absent(),
      paidUntil: prepayments && r.containsKey('paid_until')
          ? Value(_day(r['paid_until']))
          : const Value.absent(),
      nextDueOn: prepayments && r.containsKey('next_due_on')
          ? Value(_day(r['next_due_on']))
          : const Value.absent(),
      serverId: Value(serverId),
    );
    if (existing == null) {
      return (await _db.into(_db.customerRentalTable).insertReturning(fields))
          .rentalId;
    }
    await (_db.update(
      _db.customerRentalTable,
    )..where((t) => t.rentalId.equals(existing.rentalId))).write(fields);
    return existing.rentalId;
  }

  /// Local rentals with an ending, a start or a charge day not sent yet.
  Future<_Unsent> _unsent() async {
    Future<Set<String>> of(PendingEntity entity) async => {
      for (final c
          in await (_db.select(_db.pendingChangeTable)..where(
                (t) =>
                    t.entity.equals(entity.wireName) &
                    t.status.equals(PendingStatus.pending.wireName),
              ))
              .get())
        c.entityId,
    };
    final quantityChanges = await of(
      PendingEntity.customerRentalQuantityChange,
    );
    return (
      endings: await of(PendingEntity.customerRentalEnding),
      starts: await of(PendingEntity.customerRentalStart),
      schedules: await of(PendingEntity.customerRentalSchedule),
      quantities: {
        for (final c in await (_db.select(
          _db.customerRentalQuantityChangeTable,
        )..where((t) => t.changeId.isIn(quantityChanges))).get())
          c.rentalId,
      },
    );
  }

  /// The last charges as stored (whole pesos, newest first, at most 3);
  /// null when none.
  static String? _charges(Object? v) {
    if (v is! List || v.isEmpty) return null;
    return DriftRentalRepository.encodeCharges([
      // Newest first, as sent; at most 3.
      for (final c in v.whereType<Map<String, dynamic>>().take(3))
        if (c['period_start'] != null)
          RentalCharge(
            periodStart: '${c['period_start']}'.substring(0, 10),
            amount: toPesos(c['amount']),
          ),
    ]);
  }

  /// The day of a server date, which may come as a full timestamp.
  static String? _day(Object? v) => v == null ? null : '$v'.substring(0, 10);

  static DateTime? _time(Object? v) =>
      v == null ? null : DateTime.parse(v as String).toUtc();
}

typedef _Unsent = ({
  Set<String> endings,
  Set<String> starts,
  Set<String> schedules,

  /// Rentals with a quantity change not sent yet: they keep the local
  /// quantity.
  Set<String> quantities,
});
