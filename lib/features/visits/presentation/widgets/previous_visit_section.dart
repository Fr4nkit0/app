import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/domain/previous_visit.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/domain/payment_operation.dart';
import 'package:app/features/payments/presentation/payment_detail.dart';
import 'package:app/features/payments/presentation/widgets/payment_operation_tile.dart';
import 'package:app/features/visits/presentation/reschedule_day_format.dart';
import 'package:app/features/visits/presentation/visit_outcome_display.dart';
import 'package:app/features/visits/presentation/widgets/rental_prepayment_record_tile.dart';
import 'package:app/features/visits/presentation/widgets/visit_record_tile.dart';
import 'package:app/features/visits/presentation/widgets/visit_section_header.dart';
import 'package:app/features/visits/presentation/widgets/visit_status_chip.dart';

/// VISITA ANTERIOR (S6): the customer's previous visit, its day and how it
/// ended, collapsed so the visit's action stays close; expanded, what was
/// recorded at it, like the REGISTRO section but read-only.
class PreviousVisitSection extends StatelessWidget {
  const PreviousVisitSection({
    super.key,
    required this.visit,
    required this.now,
    this.containerLabels = const {},
    this.initiallyExpanded = false,
    this.isLoading = false,
    this.isEmptyConfirmed = true,
    this.status,
  });

  /// Null when the device has no earlier visit of the customer.
  final PreviousVisit? visit;

  /// Whether the visit opens showing its records (the profile's Visita
  /// tab); the visit screen keeps it collapsed so its action stays close.
  final bool initiallyExpanded;

  /// Whether the customer's history is still being looked for (S10): with
  /// no [visit] a loading line shows instead of "no visits".
  final bool isLoading;

  /// Whether, with no [visit] and not [isLoading], the customer is known to
  /// have no earlier visit; false when the history could not be checked, so
  /// only [status] says why.
  final bool isEmptyConfirmed;

  /// How the download of the customer's history went, under the visit
  /// (e.g. offline), when there is something to say.
  final Widget? status;

  /// Today, for "hace 7 días".
  final DateTime now;

  /// Container labels by catalog code, for the returns.
  final Map<String, String> containerLabels;

  @override
  Widget build(BuildContext context) {
    final visit = this.visit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const VisitSectionHeader(title: 'Visita anterior'),
        if (visit != null)
          PreviousVisitCard(
            visit: visit,
            now: now,
            containerLabels: containerLabels,
            initiallyExpanded: initiallyExpanded,
          )
        else if (isLoading)
          const _SearchingLine()
        else if (isEmptyConfirmed)
          Text(
            'Sin visitas anteriores registradas.',
            style: TextStyle(fontSize: 14, color: context.marilin.textMuted),
          ),
        ?status,
      ],
    );
  }
}

/// A compact line while the customer's history downloads (S10).
class _SearchingLine extends StatelessWidget {
  const _SearchingLine();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Row(
        children: [
          const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Buscando visitas anteriores…',
              style: TextStyle(fontSize: 14, color: context.marilin.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}

/// One visit of a customer: its day, how long ago and how it ended;
/// expanded, what was recorded at it, read-only. Used by VISITA ANTERIOR
/// and by the profile's list of visits (S13).
class PreviousVisitCard extends StatelessWidget {
  const PreviousVisitCard({
    super.key,
    required this.visit,
    required this.now,
    this.containerLabels = const {},
    this.initiallyExpanded = false,
  });

  final PreviousVisit visit;
  final DateTime now;
  final Map<String, String> containerLabels;
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final salesTotal = visit.sales
        .where((s) => !s.isCancelled)
        .fold<int>(0, (total, s) => total + (s.amount ?? 0));
    final outcome = [
      previousVisitOutcomeLabel(visit),
      if (salesTotal > 0) formatMoney(salesTotal),
    ].join(' · ');
    final records = _records();
    // An absent or rescheduled visit stands out with its state's color,
    // chip and note, without expanding (field-test-7 S1, S2).
    final status = previousVisitStatus(visit);
    final accent = status == null ? null : visitStatusColor(context, status);
    final note = visit.observations;
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(16)),
    );
    return Container(
      decoration: BoxDecoration(
        color: status == null
            ? tokens.surface
            : visitStatusWash(context, status),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: accent?.withValues(alpha: 0.45) ?? tokens.border,
        ),
      ),
      child: ExpansionTile(
        initiallyExpanded: initiallyExpanded,
        shape: shape,
        collapsedShape: shape,
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
        leading: Icon(
          previousVisitOutcomeIcon(visit),
          color: accent ?? MarilinColors.brandBlue,
        ),
        title: Text(
          '${formatTitleWeekdayDate(visit.date)} · '
          '${formatDaysAgo(visit.date, now)}',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: tokens.ink,
          ),
        ),
        subtitle: status == null
            ? Text(
                outcome,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkSecondary,
                ),
              )
            : Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    VisitStatusChip(
                      status: status,
                      rescheduledTo: visit.rescheduledTo,
                    ),
                    if (note != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        note,
                        style: TextStyle(
                          fontSize: 13,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A standing-out visit shows its note under its chip already.
          if (status == null && note != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                note,
                style: TextStyle(fontSize: 13, color: tokens.inkSecondary),
              ),
            ),
          if (records.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Sin ventas, cobros ni devoluciones.',
                style: TextStyle(fontSize: 13, color: tokens.textMuted),
              ),
            )
          else
            ...records,
        ],
      ),
    );
  }

  List<Widget> _records() {
    final validReturns = [
      for (final r in visit.returns)
        if (!r.isCancelled) r,
    ];
    final cancelledReturns = [
      for (final r in visit.returns)
        if (r.isCancelled) r,
    ];
    return [
      for (final sale in visit.sales) _sale(sale),
      for (final delivery in visit.rentalDeliveries) _rentalDelivery(delivery),
      // One card per collection, read-only (field-test-8 S7).
      for (final operation in groupPaymentOperations(
        visit.payments.map((p) => p.asPayment()),
      ))
        operation.isGrouped
            ? PaymentOperationTile(
                operation: operation,
                statusLabel: operation.isCancelled ? 'Anulado' : null,
              )
            : _payment(operation.payments.single),
      // Rental prepayments recorded on it (field-test-8 S3).
      for (final record in visit.rentalPrepayments)
        if (record.rentalPrepayment case final prepayment?)
          RentalPrepaymentRecordTile(prepayment: prepayment),
      if (validReturns.isNotEmpty) _returns(validReturns),
      if (cancelledReturns.isNotEmpty)
        _returns(cancelledReturns, isCancelled: true),
    ];
  }

  Widget _sale(CustomerRecord sale) => VisitRecordTile(
    icon: Icons.shopping_bag_outlined,
    title: 'Venta',
    detail: _items(sale, separator: 'x '),
    amount: formatMoney(sale.amount ?? 0),
    badge: SaleMethodBadge.showsOnSale(sale.saleMethod)
        ? SaleMethodBadge(method: sale.saleMethod!)
        : null,
    statusLabel: sale.isCancelled ? 'Anulada' : null,
  );

  Widget _rentalDelivery(CustomerRecord delivery) => VisitRecordTile(
    icon: Icons.local_shipping_outlined,
    title: 'Entrega de alquiler',
    detail: _items(delivery, separator: ' × '),
    statusLabel: delivery.isCancelled
        ? 'Anulada'
        : delivery.isRejected
        ? 'Rechazada'
        : null,
  );

  Widget _payment(Payment payment) => VisitRecordTile(
    icon: Icons.payments_outlined,
    title: payment.saleId == null ? 'Cobro registrado' : 'Cobro de la venta',
    detail: paymentTransferDetail(payment),
    badge: SaleMethodBadge.ofPayment(payment.type),
    amount: formatMoney(payment.amount),
    statusLabel: payment.isCancelled ? 'Anulado' : null,
  );

  Widget _returns(List<CustomerRecord> returns, {bool isCancelled = false}) {
    final returnedByType = <String, int>{};
    for (final movement in returns) {
      returnedByType.update(
        movement.containerType ?? '',
        (quantity) => quantity + movement.returnedQuantity,
        ifAbsent: () => movement.returnedQuantity,
      );
    }
    return VisitRecordTile(
      statusLabel: isCancelled ? 'Anulada' : null,
      icon: Icons.inventory_2_outlined,
      title: 'Devolución de envases',
      detail: [
        for (final MapEntry(key: type, value: quantity)
            in returnedByType.entries)
          '$quantity × ${containerLabels[type] ?? type}',
      ].join('\n'),
    );
  }

  /// One line per product, e.g. "3x Bidón 20L" for a sale (like its
  /// REGISTRO card) or "3 × Bidón 20L" for a rental delivery.
  static String _items(CustomerRecord record, {required String separator}) => [
    for (final item in record.saleItems)
      '${item.quantity}$separator${item.productName}',
  ].join('\n');
}
