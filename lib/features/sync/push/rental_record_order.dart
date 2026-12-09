import '../../../core/services/database.helper.dart';
import '../../rentals/data/repositories/drift_rental.repository.dart';
import '../data/repositories/pending_change.repository.dart';
import '../domain/models/pending_change.dart';
import 'references.dart';

/// The visit a queued rental start waits for while it is open: the one its
/// first queued change was made in.
String? startVisitOf(List<PendingChange> queued) =>
    queued.first.payload?[DriftRentalRepository.visitIdKey] as String?;

/// The visit a quantity change waits for while it is open: the server
/// reads it only when dispensers moved ([moved]), so only then.
String? quantityChangeVisitOf(
  CustomerRentalQuantityChangeTableData change,
  int moved,
) => moved > 0 ? change.visitId : null;

/// The dispensers [changeId] moved, as its record carries them.
Future<int> quantityChangeMoved(AppDatabase db, String changeId) =>
    carriedDispensers(db, (t) => t.rentalQuantityChangeId.equals(changeId));

/// The visit a queued rental ending waits for while it is open: the one of
/// its latest queued change, only with RENTAL_DELIVERIES
/// ([rentalDeliveries]).
String? endingVisitOf(
  List<PendingChange> queued, {
  required bool rentalDeliveries,
}) => rentalDeliveries
    ? (queued.last.payload?[DriftRentalRepository.visitIdKey] as String?)
    : null;

/// The records of one rental (its start, quantity changes, prepayments and
/// ending) reach the server in the order they were made: the server applies
/// them as they come, so one that overtook an earlier one would leave the
/// rental wrong.
///
/// Read once per plan from the pending queue (`pending_changes`, in queue
/// order): a record waits in this cycle while an earlier record of its
/// rental is still pending and will not go before it in this push, that is
/// when that one waits itself (for its open visit, or for an earlier one)
/// or goes later in the push order (starts, then quantity changes, …,
/// then endings). Rejected and dismissed records are not pending, so they
/// never hold. Records of other rentals never hold.
class RentalRecordOrder {
  RentalRecordOrder._(
    this._db,
    this._today,
    this._rentalDeliveries,
    this._units,
  );

  final AppDatabase _db;
  final DateTime _today;
  final bool _rentalDeliveries;

  /// Pending records by rental, each in queue order.
  final Map<String, List<_Unit>> _units;

  /// Wait state of the records already decided, by unit.
  final Map<_Unit, bool> _waits = {};

  /// Reads the pending rental records of [db]; [rentalDeliveries] tells
  /// whether an ending waits for its open visit.
  static Future<RentalRecordOrder> load(
    AppDatabase db, {
    required DateTime today,
    required bool rentalDeliveries,
  }) async {
    final pending = [
      for (final c in await DriftPendingChangeRepository(db).getPending())
        if (_rank.containsKey(c.entity)) c,
    ];
    final changeIds = {
      for (final c in pending)
        if (c.entity == PendingEntity.customerRentalQuantityChange) c.entityId,
    };
    final rentalOfChange = <String, String>{
      if (changeIds.isNotEmpty)
        for (final row in await (db.select(
          db.customerRentalQuantityChangeTable,
        )..where((t) => t.changeId.isIn(changeIds))).get())
          row.changeId: row.rentalId,
    };
    final prepaymentIds = {
      for (final c in pending)
        if (c.entity == PendingEntity.rentalPrepayment) c.entityId,
    };
    final rentalOfPrepayment = <String, String>{
      if (prepaymentIds.isNotEmpty)
        for (final row in await (db.select(
          db.rentalPrepaymentTable,
        )..where((t) => t.prepaymentId.isIn(prepaymentIds))).get())
          row.prepaymentId: row.rentalId,
    };

    final byKey = <(PendingEntity, String), _Unit>{};
    final units = <String, List<_Unit>>{};
    for (final c in pending) {
      final rentalId = switch (c.entity) {
        PendingEntity.customerRentalQuantityChange =>
          rentalOfChange[c.entityId],
        PendingEntity.rentalPrepayment => rentalOfPrepayment[c.entityId],
        _ => c.entityId,
      };
      if (rentalId == null) continue;
      final unit = byKey.putIfAbsent((c.entity, c.entityId), () {
        final created = _Unit(c.entity, c.entityId);
        units.putIfAbsent(rentalId, () => []).add(created);
        return created;
      });
      unit.queued.add(c);
    }
    return RentalRecordOrder._(db, today, rentalDeliveries, units);
  }

  /// Whether the record of [entity] for [entityId] (the rental's id for a
  /// start or ending, the change's id for a quantity change, the
  /// prepayment's id for a prepayment) of
  /// [rentalId] waits for an earlier record of the same rental.
  Future<bool> waitsForEarlier(
    PendingEntity entity,
    String entityId, {
    required String rentalId,
  }) async {
    final units = _units[rentalId] ?? const <_Unit>[];
    final at = units.indexWhere(
      (u) => u.entity == entity && u.entityId == entityId,
    );
    if (at < 0) return false;
    return _waitsBefore(units, at);
  }

  /// Whether one of the records before [at] keeps the one at [at] waiting.
  Future<bool> _waitsBefore(List<_Unit> units, int at) async {
    final rank = _rank[units[at].entity]!;
    for (var i = 0; i < at; i++) {
      final earlier = units[i];
      if (_rank[earlier.entity]! > rank) return true;
      if (await _unitWaits(units, i)) return true;
    }
    return false;
  }

  /// Whether the record at [at] is not sent in this push.
  Future<bool> _unitWaits(List<_Unit> units, int at) async {
    final unit = units[at];
    final known = _waits[unit];
    if (known != null) return known;
    final waits =
        await awaitsOpenVisit(_db, await _visitOf(unit), today: _today) ||
        await _waitsBefore(units, at);
    _waits[unit] = waits;
    return waits;
  }

  Future<String?> _visitOf(_Unit unit) async {
    switch (unit.entity) {
      case PendingEntity.customerRentalStart:
        return startVisitOf(unit.queued);
      case PendingEntity.customerRentalEnding:
        return endingVisitOf(unit.queued, rentalDeliveries: _rentalDeliveries);
      case PendingEntity.customerRentalQuantityChange:
        final change = await (_db.select(
          _db.customerRentalQuantityChangeTable,
        )..where((t) => t.changeId.equals(unit.entityId))).getSingleOrNull();
        if (change == null) return null;
        return quantityChangeVisitOf(
          change,
          await quantityChangeMoved(_db, unit.entityId),
        );
      case PendingEntity.rentalPrepayment:
        final prepayment =
            await (_db.select(_db.rentalPrepaymentTable)
                  ..where((t) => t.prepaymentId.equals(unit.entityId)))
                .getSingleOrNull();
        return prepayment?.visitId;
      default:
        return null;
    }
  }

  /// The push order of the rental records (SyncEngine.defaultPushers).
  static const _rank = {
    PendingEntity.customerRentalStart: 0,
    PendingEntity.customerRentalQuantityChange: 1,
    // Only queued with RENTAL_PREPAYMENTS (S6, #7).
    PendingEntity.rentalPrepayment: 2,
    PendingEntity.customerRentalEnding: 3,
  };
}

/// One record of a rental and the queued changes it is built from.
class _Unit {
  _Unit(this.entity, this.entityId);

  final PendingEntity entity;
  final String entityId;
  final List<PendingChange> queued = [];
}
