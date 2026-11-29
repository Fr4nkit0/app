import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/services/database.helper.dart';
import '../../sales/data/database/record_status.dart';
import '../../payments/domain/models/payment.dart';
import '../../sales/domain/models/payment_method.dart';
import 'pull_applier.dart';

/// Today's sales, carried only by the bootstrap so a reinstalled device
/// rebuilds the day's work; the incremental pull does not send them.
///
/// Rows are written directly, never through the sale repository: the
/// server balances and truck inventory already include these sales, so
/// they move no balance or stock and nothing is queued for push.
///
/// A cancelled sale is stored as cancelled, with its credit note. The
/// method is `credit` for a credit sale and `cash` otherwise until
/// [settleFromPayments] reads it from the downloaded payments.
class SaleApplier {
  SaleApplier(this._db);

  final AppDatabase _db;

  /// A sale already on the device (by client uuid or server id) is only
  /// linked to its server id. Lines whose product the download did not
  /// carry are dropped. Returns the ids of the sales it created.
  Future<Set<String>> storeToday(List<Json> sales, PullContext context) async {
    final created = <String>{};
    for (final s in sales) {
      final serverId = s['id'] as int;
      final clientUuid = s['client_uuid'] as String?;
      final existing =
          await (_db.select(_db.saleTable)..where(
                (t) =>
                    t.serverId.equals(serverId) |
                    (clientUuid == null
                        ? const Constant(false)
                        : t.saleId.equals(clientUuid)),
              ))
              .getSingleOrNull();
      if (existing != null) {
        await (_db.update(_db.saleTable)
              ..where((t) => t.saleId.equals(existing.saleId)))
            .write(SaleTableCompanion(serverId: Value(serverId)));
        context.ids.recordSale(serverId, existing.saleId);
        continue;
      }
      final customerId = await context.ids.customer(s['customer_id'] as int?);
      if (customerId == null) continue;
      final cancelled = s['status'] == 'cancelled';

      final saleId = clientUuid ?? const Uuid().v4();
      final total = toPesos(s['total']);
      final isCredit = s['is_credit_sale'] == true;
      final date = DateTime.parse(s['date'] as String).toLocal();
      await _db
          .into(_db.saleTable)
          .insert(
            SaleTableCompanion.insert(
              saleId: Value(saleId),
              customerId: customerId,
              totalAmount: total,
              paymentMethod:
                  (isCredit ? PaymentMethod.credit : PaymentMethod.cash).name,
              saleDate: Value(date),
              quantity: 0,
              shipping_amount: 0,
              visitId: Value(
                await context.ids.stopOfVisit(s['visit_id'] as int?),
              ),
              serverId: Value(serverId),
              status: Value(
                cancelled ? RecordStatus.cancelled : RecordStatus.confirmed,
              ),
              // Absent on a server that does not know it yet: no credit.
              creditApplied: Value(
                s['credit_applied'] == null ? 0 : toPesos(s['credit_applied']),
              ),
            ),
          );
      context.ids.recordSale(serverId, saleId);
      created.add(saleId);
      for (final d in jsonList(s['details'])) {
        final productId = await context.ids.product(d['product_id'] as int?);
        if (productId == null) continue;
        final quantity = toDouble(d['quantity']).round();
        final unitPrice = toPesos(d['unit_price']);
        // Units taken from the customer's units in favor; absent = 0.
        final prepaid = d['prepaid_quantity'] == null
            ? 0
            : toDouble(d['prepaid_quantity']).round();
        await _db
            .into(_db.saleItemTable)
            .insert(
              SaleItemTableCompanion.insert(
                saleId: saleId,
                productId: productId,
                quantity: quantity,
                prepaidQuantity: Value(prepaid),
                unitPrice: unitPrice,
                subtotal: (quantity - prepaid) * unitPrice,
                agreementServerId: Value(d['customer_agreement_id'] as int?),
                serverId: Value(d['id'] as int?),
              ),
            );
      }
      // The ledger line only; the downloaded balance already counts it.
      await _db
          .into(_db.customerAccountEntryTable)
          .insert(
            CustomerAccountEntryTableCompanion.insert(
              customerId: customerId,
              saleId: Value(saleId),
              entryType: 'SALE',
              amount: total,
              direction: 1,
              createdAt: Value(date),
              description: Value(isCredit ? 'Credit sale' : 'Sale'),
            ),
          );
      if (cancelled) {
        await _db
            .into(_db.customerAccountEntryTable)
            .insert(
              CustomerAccountEntryTableCompanion.insert(
                customerId: customerId,
                saleId: Value(saleId),
                entryType: 'CREDIT_NOTE',
                amount: total,
                direction: -1,
                createdAt: Value(date),
                description: const Value('Sale cancelled'),
              ),
            );
      }
    }
    return created;
  }

  /// Sets the method of each of [saleIds] from its stored payments: cash
  /// only, transfer only, both (mixed, with the split) or none (credit). A
  /// confirmed sale counts its confirmed payments; a cancelled one, the
  /// payments cancelled with it.
  Future<void> settleFromPayments(Set<String> saleIds) async {
    for (final saleId in saleIds) {
      final sale = await (_db.select(
        _db.saleTable,
      )..where((t) => t.saleId.equals(saleId))).getSingle();
      final payments =
          await (_db.select(_db.paymentTable)..where(
                (t) =>
                    t.saleId.equals(saleId) &
                    (sale.status == RecordStatus.cancelled
                        ? const Constant(true)
                        : t.status.equals(RecordStatus.confirmed)),
              ))
              .get();
      int paidBy(PaymentType type) => payments
          .where((p) => PaymentType.fromDb(p.paymentMethod) == type)
          .fold(0, (sum, p) => sum + p.amount);
      final cash = paidBy(PaymentType.cash);
      final transfer = paidBy(PaymentType.transfer);
      final method = payments.isEmpty
          ? PaymentMethod.credit
          : cash > 0 && transfer > 0
          ? PaymentMethod.mixed
          : transfer > 0
          ? PaymentMethod.transfer
          : PaymentMethod.cash;
      final mixed = method == PaymentMethod.mixed;
      await (_db.update(
        _db.saleTable,
      )..where((t) => t.saleId.equals(saleId))).write(
        SaleTableCompanion(
          paymentMethod: Value(method.name),
          cashAmount: Value(mixed ? cash : null),
          transferAmount: Value(mixed ? transfer : null),
        ),
      );
    }
  }
}
