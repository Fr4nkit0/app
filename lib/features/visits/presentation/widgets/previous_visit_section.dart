import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/domain/previous_visit.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/presentation/payment_detail.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/visits/presentation/reschedule_day_format.dart';
import 'package:app/features/visits/presentation/visit_outcome_display.dart';
import 'package:app/features/visits/presentation/widgets/visit_record_tile.dart';
import 'package:app/features/visits/presentation/widgets/visit_section_header.dart';

/// VISITA ANTERIOR (S6): the customer's previous visit, its day and how it
/// ended, collapsed so the visit's action stays close; expanded, what was
/// recorded at it, like the REGISTRO section but read-only.
class PreviousVisitSection extends StatelessWidget {
  const PreviousVisitSection({
    super.key,
    required this.visit,
    required this.now,
    this.containerLabels = const {},
  });

  /// Null when the device has no earlier visit of the customer.
  final PreviousVisit? visit;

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
        if (visit == null)
          Text(
            'Sin visitas anteriores registradas.',
            style: TextStyle(fontSize: 14, color: context.marilin.textMuted),
          )
        else
          _PreviousVisitCard(
            visit: visit,
            now: now,
            containerLabels: containerLabels,
          ),
      ],
    );
  }
}

class _PreviousVisitCard extends StatelessWidget {
  const _PreviousVisitCard({
    required this.visit,
    required this.now,
    required this.containerLabels,
  });

  final PreviousVisit visit;
  final DateTime now;
  final Map<String, String> containerLabels;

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
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(16)),
    );
    return Container(
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.border),
      ),
      child: ExpansionTile(
        shape: shape,
        collapsedShape: shape,
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
        leading: Icon(
          previousVisitOutcomeIcon(visit),
          color: MarilinColors.brandBlue,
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
        subtitle: Text(
          outcome,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: tokens.inkSecondary,
          ),
        ),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (visit.observations case final note?)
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
      for (final payment in visit.payments) _payment(payment),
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
    badge: SaleMethodBadge(method: sale.saleMethod ?? PaymentMethod.cash),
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

  Widget _payment(CustomerRecord payment) => VisitRecordTile(
    icon: Icons.payments_outlined,
    title: payment.saleId == null ? 'Cobro registrado' : 'Cobro de la venta',
    detail: paymentDetail(
      Payment(
        id: payment.id,
        customerId: '',
        amount: payment.amount ?? 0,
        type: payment.paymentType ?? PaymentType.cash,
        createdAt: payment.date,
        transferDate: payment.transferDate,
      ),
    ),
    amount: formatMoney(payment.amount ?? 0),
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
