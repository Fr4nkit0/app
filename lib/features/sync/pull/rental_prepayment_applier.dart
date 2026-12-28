import 'package:drift/drift.dart';

import '../../../core/services/database.helper.dart';
import '../../payments/domain/transfer_date.dart';
import '../../rentals/data/repositories/rental_prepayment.repository.dart';
import '../../rentals/domain/models/rental_prepayment.dart';
import '../data/repositories/pending_change.repository.dart';
import '../domain/models/pending_change.dart';
import '../push/rental_prepayment_cancellation_pusher.dart';
import 'pull_applier.dart';

/// Rental prepayments as the server holds them (S6, #7): the bootstrap's
/// and the pull's `rental_prepayments` rows and the pull's
/// `rental_prepayment_cancellations` events. Every key may be absent.
///
/// A row is matched by its client `uuid` or its server `id`, and its rental
/// by `customer_rental_id` among the rentals on the device (one of a rental
/// not on the device is dropped). One with a change still waiting to be
/// pushed keeps its local values and only learns its server id. A 'MIXED'
/// row keeps its `cash_amount` and `transfer_amount` (field test 8, S4).
/// Nothing is queued: the server already holds all of it.
class RentalPrepaymentApplier implements PullApplier {
  RentalPrepaymentApplier(this._db, {DateTime Function()? now})
    : _now = now ?? DateTime.now,
      _prepayments = DriftRentalPrepaymentRepository(_db),
      _queue = DriftPendingChangeRepository(_db);

  final AppDatabase _db;
  final DateTime Function() _now;
  final DriftRentalPrepaymentRepository _prepayments;
  final PendingChangeRepository _queue;

  /// Stores the bootstrap's prepayments.
  Future<void> storeAll(List<Json> rows) async {
    for (final row in rows) {
      await _store(row);
    }
  }

  @override
  Future<void> applyChanges(
    Map<String, List<Json>> rows,
    PullContext context,
  ) async {
    for (final row in rows['rental_prepayments'] ?? const <Json>[]) {
      await _store(row);
    }
    for (final event
        in rows['rental_prepayment_cancellations'] ?? const <Json>[]) {
      await _cancel(event);
    }
  }

  Future<void> _store(Json row) async {
    final serverId = row['id'] as int?;
    final uuid = (row['uuid'] ?? row['client_uuid']) as String?;
    final recordedAt = row['recorded_at'] as String?;
    final rentalServerId = row['customer_rental_id'] as int?;
    if ((serverId == null && uuid == null) ||
        recordedAt == null ||
        rentalServerId == null) {
      return;
    }
    final rental = await (_db.select(
      _db.customerRentalTable,
    )..where((t) => t.serverId.equals(rentalServerId))).getSingleOrNull();
    if (rental == null) return;

    final existing = await _local(serverId: serverId, uuid: uuid);
    final id =
        existing?.prepaymentId ??
        uuid ??
        RentalPrepaymentCancellationPusher.serverOnlyId(serverId!);
    if (existing != null && await _prepayments.hasUnsent(id)) {
      if (serverId != null) await _prepayments.linkServerId(id, serverId);
      return;
    }

    final cancelledAt = _date(row['cancelled_at']);
    final cancelled =
        RentalPrepaymentStatus.fromWire(row['status']) ==
            RentalPrepaymentStatus.cancelled ||
        cancelledAt != null;
    final periods = row['periods'] as int? ?? 1;
    final amount = toPesos(row['amount']);
    final method = RentalPrepaymentMethod.fromWire(row['payment_method']);
    final mixed = method == RentalPrepaymentMethod.mixed;
    await _prepayments.storeFromServer(
      RentalPrepayment(
        id: id,
        rentalId: rental.rentalId,
        customerId: rental.customerId,
        periods: periods,
        periodFee: row['period_fee'] == null
            ? amount ~/ periods
            : toPesos(row['period_fee']),
        amount: amount,
        method: method,
        cashAmount: mixed ? _pesosOrNull(row['cash_amount']) : null,
        transferAmount: mixed ? _pesosOrNull(row['transfer_amount']) : null,
        transferDate: TransferDate.fromWire(row['transfer_date']),
        visitId: existing?.visitId,
        recordedAt: DateTime.parse(recordedAt).toLocal(),
        status: cancelled
            ? RentalPrepaymentStatus.cancelled
            : RentalPrepaymentStatus.active,
        consumedPeriods: row['consumed_periods'] as int? ?? 0,
        pushed: true,
        cancelledAt: cancelled ? cancelledAt ?? _now() : null,
        cancellationReason: cancelled
            ? (row['cancellation_reason'] ?? row['reason']) as String? ??
                  existing?.cancellationReason
            : null,
      ),
      serverId: serverId ?? existing?.serverId,
    );
  }

  /// A cancellation of a prepayment on the device that is not cancelled yet
  /// is applied; one already cancelled keeps its own. A queued cancellation
  /// of it is settled, since the server already holds it.
  Future<void> _cancel(Json event) async {
    final local = await _local(
      serverId: event['rental_prepayment_id'] as int?,
      uuid:
          (event['rental_prepayment_uuid'] ?? event['client_uuid']) as String?,
    );
    if (local == null) return;
    if (local.cancelledAt == null) {
      await _prepayments.cancel(
        local.prepaymentId,
        at: _date(event['cancelled_at']) ?? _now(),
        reason: event['reason'] as String?,
        queue: false,
      );
    }
    final queued = [
      for (final change in await _queue.getPending())
        if (change.entity == PendingEntity.rentalPrepaymentCancellation &&
            change.entityId == local.prepaymentId)
          change.id,
    ];
    await _queue.markSent(queued);
  }

  Future<RentalPrepaymentTableData?> _local({
    int? serverId,
    String? uuid,
  }) async {
    if (serverId == null && uuid == null) return null;
    return (_db.select(_db.rentalPrepaymentTable)
          ..where(
            (t) =>
                (serverId == null
                    ? const Constant(false)
                    : t.serverId.equals(serverId)) |
                (uuid == null
                    ? const Constant(false)
                    : t.prepaymentId.equals(uuid)),
          )
          ..limit(1))
        .getSingleOrNull();
  }

  static int? _pesosOrNull(Object? value) =>
      value == null ? null : toPesos(value);

  static DateTime? _date(Object? value) =>
      value is String ? DateTime.parse(value).toLocal() : null;
}
