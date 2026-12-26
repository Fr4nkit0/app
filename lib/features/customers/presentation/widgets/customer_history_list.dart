import 'package:flutter/material.dart';

import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/balance_corrections/domain/models/balance_correction.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/presentation/widgets/history_date_utils.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/presentation/widgets/cancel_record_dialog.dart';
import 'package:app/features/visits/presentation/visit_outcome_display.dart';
import 'package:app/features/visits/presentation/widgets/visit_record_tile.dart';
import 'package:app/features/visits/presentation/widgets/visit_status_chip.dart';

/// The customer's records, newest first, shown like the visit REGISTRO.
class CustomerHistoryList extends StatelessWidget {
  const CustomerHistoryList({
    super.key,
    required this.records,
    required this.containerLabels,
    required this.now,
    required this.onCancelSale,
    required this.onCancelPayment,
    required this.onCancelRentalDelivery,
    this.onShowMore,
    this.status,
  });

  final List<CustomerRecord> records;

  /// Short name of each container type by its catalog code.
  final Map<String, String> containerLabels;

  /// Decides which records can still be cancelled.
  final DateTime now;

  /// The driver asked to cancel the sale or payment with this id.
  final ValueChanged<String> onCancelSale;
  final ValueChanged<String> onCancelPayment;
  final ValueChanged<String> onCancelRentalDelivery;

  /// Asks for older records; null when every record is shown.
  final VoidCallback? onShowMore;

  /// How the download of the customer's server history goes (S3), under
  /// the records.
  final Widget? status;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          for (final record in records) _tile(context, record),
          ?status,
          if (onShowMore != null)
            TextButton(onPressed: onShowMore, child: const Text('Ver más')),
        ],
      ),
    );
  }

  /// A record's card; an absent or rescheduled visit stands out with its
  /// state's color and chip (field-test-7 S1, S2).
  Widget _tile(BuildContext context, CustomerRecord record) {
    final visitStatus = _visitStatus(record);
    return VisitRecordTile(
      icon: _icon(record.type),
      title: _title(record.type),
      detail: [
        '${historySectionLabelForDate(record.date)} · '
            '${formatClockTime(record.date)}',
        ..._details(record),
      ].join('\n'),
      amount: record.amount == null ? null : formatMoney(record.amount!),
      statusLabel: _statusLabel(record),
      action: record.isCancellableOn(now) ? _cancelAction(record) : null,
      badge: visitStatus == null
          ? null
          : VisitStatusChip(
              status: visitStatus,
              rescheduledTo: record.rescheduledTo,
            ),
      accentColor: visitStatus == null
          ? null
          : visitStatusColor(context, visitStatus),
      backgroundColor: visitStatus == null
          ? null
          : visitStatusWash(context, visitStatus),
    );
  }

  static VisitStatus? _visitStatus(CustomerRecord record) =>
      record.type == CustomerRecordType.visit
      ? visitStatusOf(
          code: record.outcomeCode,
          triggersReschedule: record.outcomeTriggersReschedule,
        )
      : null;

  /// Off-route sales, payments and rental deliveries; a visit's are
  /// cancelled from the visit.
  Widget _cancelAction(CustomerRecord record) => switch (record.type) {
    CustomerRecordType.payment => CancelRecordAction(
      label: 'Anular cobro',
      onPressed: () => onCancelPayment(record.id),
    ),
    CustomerRecordType.rentalDelivery => CancelRecordAction(
      label: 'Anular entrega',
      onPressed: () => onCancelRentalDelivery(record.id),
    ),
    _ => CancelRecordAction(
      label: 'Anular venta',
      onPressed: () => onCancelSale(record.id),
    ),
  };

  static String? _statusLabel(CustomerRecord record) {
    if (!record.isCancelled) return null;
    final isPayment = record.type == CustomerRecordType.payment;
    if (record.cancelledByAdmin) {
      return isPayment
          ? 'Anulado por el administrador'
          : 'Anulada por el administrador';
    }
    return isPayment ? 'Anulado' : 'Anulada';
  }

  static IconData _icon(CustomerRecordType type) => switch (type) {
    CustomerRecordType.visit => Icons.place_outlined,
    CustomerRecordType.sale => Icons.shopping_bag_outlined,
    CustomerRecordType.payment => Icons.payments_outlined,
    CustomerRecordType.containerMovement => Icons.inventory_2_outlined,
    CustomerRecordType.rentalDelivery => Icons.local_shipping_outlined,
    CustomerRecordType.balanceCorrection => Icons.fact_check_outlined,
  };

  static String _title(CustomerRecordType type) => switch (type) {
    CustomerRecordType.visit => 'Visita',
    CustomerRecordType.sale => 'Venta',
    CustomerRecordType.payment => 'Cobro',
    CustomerRecordType.containerMovement => 'Envases',
    CustomerRecordType.rentalDelivery => 'Entrega de alquiler',
    CustomerRecordType.balanceCorrection => 'Corrección de saldo',
  };

  List<String> _details(CustomerRecord record) => switch (record.type) {
    // A visit that stands out names its state in its chip, not with the
    // catalog's name (field-test-7 S1).
    CustomerRecordType.visit => [
      if (_visitStatus(record) == null) ?record.outcomeName,
      ?record.observations,
    ],
    CustomerRecordType.sale => [
      for (final item in record.saleItems)
        '${item.quantity} × ${item.productName}',
      ?record.saleMethod?.label,
    ],
    // Every unit from the units in favor: no amount and no method (S1).
    CustomerRecordType.rentalDelivery => [
      for (final item in record.saleItems)
        '${item.quantity} × ${item.productName}',
    ],
    CustomerRecordType.payment => [
      switch (record.paymentType) {
        PaymentType.transfer => 'Transferencia',
        PaymentType.credit => 'Fiado',
        PaymentType.cash || null => 'Efectivo',
      },
      ?record.observations,
    ],
    CustomerRecordType.containerMovement => [
      [
        containerLabels[record.containerType] ?? record.containerType ?? '',
        if (record.deliveredQuantity > 0) 'Entregó ${record.deliveredQuantity}',
        if (record.returnedQuantity > 0) 'Devolvió ${record.returnedQuantity}',
      ].join(' · '),
    ],
    CustomerRecordType.balanceCorrection => [
      ?_correctionChange(record),
      ?record.observations,
    ],
  };

  /// What the correction changed, e.g. "Envases Bidón 20L: 3 → 5".
  String? _correctionChange(CustomerRecord record) {
    final seen = record.seenBalance;
    final counted = record.countedBalance;
    if (seen == null || counted == null) return null;
    return switch (record.correctionTarget) {
      BalanceTarget.debt =>
        '${formatAccountBalance(seen)} → ${formatAccountBalance(counted)}',
      BalanceTarget.containers =>
        'Envases ${containerLabels[record.containerType] ?? record.containerType ?? ''}: '
            '$seen → $counted',
      BalanceTarget.units =>
        'Bidones a favor ${record.productName ?? ''}: $seen → $counted',
      null => '$seen → $counted',
    };
  }
}
