import '../../../core/services/database.helper.dart';
import '../../rentals/data/repositories/rental_prepayment.repository.dart';
import '../domain/models/pending_change.dart';
import 'entity_pusher.dart';
import 'sale_cancellation_pusher.dart' show cancellationUuid;

/// Cancellations of pushed rental prepayments (S6, #7, D9), referenced by
/// the prepayment's client uuid (`rental_prepayment_uuid`), or by its
/// server id when it came from the server without one. The server refuses
/// one whose periods were already used ("No se puede anular: ya se usó al
/// menos una cuota adelantada."), which brings the prepayment back.
class RentalPrepaymentCancellationPusher
    implements EntityPusher, RejectionAware {
  RentalPrepaymentCancellationPusher(this._db)
    : _prepayments = DriftRentalPrepaymentRepository(_db);

  static const missing =
      'El adelanto de alquiler anulado ya no existe en el dispositivo.';

  /// Local id of a prepayment downloaded without a client uuid.
  static String serverOnlyId(int serverId) => 'server-prepayment-$serverId';

  final AppDatabase _db;
  final DriftRentalPrepaymentRepository _prepayments;

  @override
  PendingEntity get entity => PendingEntity.rentalPrepaymentCancellation;

  @override
  String get wireKey => 'rental_prepayment_cancellations';

  @override
  Future<PushPlan> plan(List<PendingChange> changes) async {
    final idsByPrepayment = <String, List<int>>{};
    for (final c in changes) {
      idsByPrepayment.putIfAbsent(c.entityId, () => []).add(c.id);
    }

    final records = <PushRecord>[];
    final rejections = <LocalRejection>[];
    for (final MapEntry(key: id, value: ids) in idsByPrepayment.entries) {
      final row = await (_db.select(
        _db.rentalPrepaymentTable,
      )..where((t) => t.prepaymentId.equals(id))).getSingleOrNull();
      if (row == null || row.cancelledAt == null) {
        rejections.add(LocalRejection(ids, missing));
        continue;
      }
      final serverOnly =
          row.serverId != null && id == serverOnlyId(row.serverId!);
      final uuid = cancellationUuid('rental_prepayment', id, ids.first);
      records.add(
        PushRecord(
          uuid: uuid,
          localId: id,
          changeIds: ids,
          body: {
            'uuid': uuid,
            if (serverOnly)
              'rental_prepayment_id': row.serverId
            else
              'rental_prepayment_uuid': id,
            'cancelled_at': row.cancelledAt!.toUtc().toIso8601String(),
            'reason': row.cancellationReason,
          },
        ),
      );
    }
    return PushPlan(records: records, rejections: rejections);
  }

  /// The server answers the prepayment's own id, which it already has.
  @override
  Future<void> applyAccepted(PushRecord record, int serverId) async {}

  @override
  Future<void> applyRejected(String localId, {Json? current}) =>
      _prepayments.undoCancellation(localId);
}
