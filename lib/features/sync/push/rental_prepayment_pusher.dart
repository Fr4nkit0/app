import '../../../core/services/database.helper.dart';
import '../../rentals/data/repositories/rental_prepayment.repository.dart';
import '../../rentals/domain/models/rental_prepayment.dart';
import '../domain/models/pending_change.dart';
import 'entity_pusher.dart';
import 'references.dart';
import 'rental_record_order.dart';

/// Rental prepayments (S6, #7, contract L11): whole periods of a rental
/// paid ahead, sent after the rental starts and quantity changes, only with
/// RENTAL_PREPAYMENTS. A mixed one sends its `cash_amount` and
/// `transfer_amount` in place of `payment_method` (field test 8, S4). The
/// rental goes by its server id once it has one,
/// by its client uuid otherwise (a start of the same request). One made in
/// a visit still open waits so it travels linked to it (`visit_uuid`), and
/// so does one whose rental has an earlier record still waiting. A refused
/// prepayment leaves the device; the server's rejections are Spanish texts.
class RentalPrepaymentPusher implements EntityPusher, RejectionAware {
  RentalPrepaymentPusher(this._db, {DateTime Function()? today})
    : _prepayments = DriftRentalPrepaymentRepository(_db),
      _today = today ?? DateTime.now;

  static const missing =
      'El adelanto de alquiler ya no existe en el dispositivo.';
  static const missingRental =
      'El alquiler del adelanto ya no existe en el dispositivo.';

  final AppDatabase _db;
  final DriftRentalPrepaymentRepository _prepayments;
  final DateTime Function() _today;

  @override
  PendingEntity get entity => PendingEntity.rentalPrepayment;

  @override
  String get wireKey => 'rental_prepayments';

  @override
  Future<PushPlan> plan(List<PendingChange> changes) async {
    final idsByPrepayment = <String, List<int>>{};
    for (final c in changes) {
      idsByPrepayment.putIfAbsent(c.entityId, () => []).add(c.id);
    }

    final order = await RentalRecordOrder.load(
      _db,
      today: _today(),
      rentalDeliveries: true,
    );
    final records = <PushRecord>[];
    final rejections = <LocalRejection>[];
    for (final MapEntry(key: id, value: ids) in idsByPrepayment.entries) {
      final row = await (_db.select(
        _db.rentalPrepaymentTable,
      )..where((t) => t.prepaymentId.equals(id))).getSingleOrNull();
      if (row == null) {
        rejections.add(LocalRejection(ids, missing));
        continue;
      }
      final rental = await (_db.select(
        _db.customerRentalTable,
      )..where((t) => t.rentalId.equals(row.rentalId))).getSingleOrNull();
      if (rental == null) {
        rejections.add(LocalRejection(ids, missingRental));
        continue;
      }
      if (await awaitsOpenVisit(_db, row.visitId, today: _today())) continue;
      if (await order.waitsForEarlier(entity, id, rentalId: rental.rentalId)) {
        continue;
      }
      final visit = await resolveVisit(_db, row.visitId);

      records.add(
        PushRecord(
          uuid: id,
          changeIds: ids,
          body: {
            'uuid': id,
            ...reference(
              'customer_rental',
              serverId: rental.serverId,
              uuid: rental.rentalId,
            ),
            'periods': row.periods,
            'amount': row.amount,
            ..._method(row),
            if (row.transferDate != null) 'transfer_date': row.transferDate,
            if (visit != null) 'visit_uuid': visit.visitId,
            'recorded_at': row.recordedAt.toUtc().toIso8601String(),
          },
        ),
      );
    }
    return PushPlan(records: records, rejections: rejections);
  }

  /// A single method's `payment_method`; a mixed one's `cash_amount` and
  /// `transfer_amount` instead (field test 8, S4), as the server reads it.
  static Map<String, Object?> _method(RentalPrepaymentTableData row) =>
      RentalPrepaymentMethod.fromWire(row.paymentMethod) ==
          RentalPrepaymentMethod.mixed
      ? {'cash_amount': row.cashAmount, 'transfer_amount': row.transferAmount}
      : {'payment_method': row.paymentMethod};

  @override
  Future<void> applyAccepted(PushRecord record, int serverId) =>
      _prepayments.linkServerId(record.localId, serverId);

  @override
  Future<void> applyRejected(String localId, {Json? current}) =>
      _prepayments.takeBack(localId);
}
