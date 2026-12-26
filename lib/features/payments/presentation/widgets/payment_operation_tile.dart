import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/payments/domain/payment_operation.dart';
import 'package:app/features/payments/presentation/payment_detail.dart';
import 'package:app/features/visits/presentation/widgets/visit_record_tile.dart';

/// One cobro made of several payments (field-test-8 S7): each concept
/// inside (Venta / Deuda anterior) with its method and amount, and the
/// consolidated total, shaped like a [VisitRecordTile].
class PaymentOperationTile extends StatelessWidget {
  const PaymentOperationTile({
    super.key,
    required this.operation,
    this.title = 'Cobro',
    this.detail,
    this.statusLabel,
    this.syncStatus,
    this.action,
  });

  final PaymentOperation operation;
  final String title;

  /// A line under the title, e.g. the day and time on the profile.
  final String? detail;

  /// Shown when the whole cobro no longer counts; its total is struck
  /// through.
  final String? statusLabel;

  /// Whether its payments still have to reach the server, below it on the
  /// left.
  final Widget? syncStatus;

  /// What the driver can do with the cobro, below it on the right.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final isVoid = statusLabel != null;
    final detail = this.detail;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.payments_outlined,
                color: MarilinColors.brandBlue,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: tokens.ink,
                      ),
                    ),
                    if (detail != null && detail.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        detail,
                        style: TextStyle(
                          fontSize: 13,
                          color: tokens.inkSecondary,
                          height: 1.3,
                        ),
                      ),
                    ],
                    if (statusLabel != null) ...[
                      const SizedBox(height: 6),
                      RecordStatusBadge(label: statusLabel!),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final concept in operation.concepts) _ConceptRow(concept),
          Divider(height: 16, color: tokens.border),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Total',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: tokens.ink,
                  ),
                ),
              ),
              Text(
                formatMoney(operation.total),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: isVoid ? tokens.inkHint : tokens.ink,
                  decoration: isVoid ? TextDecoration.lineThrough : null,
                ),
              ),
            ],
          ),
          if (syncStatus != null || action != null)
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: syncStatus,
                  ),
                ),
                ?action,
              ],
            ),
        ],
      ),
    );
  }
}

/// A concept of the cobro: its label, method badge and amount; a cancelled
/// one is struck through.
class _ConceptRow extends StatelessWidget {
  const _ConceptRow(this.concept);

  final PaymentConcept concept;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final transferDetail = paymentTransferDetail(concept.payment);
    final struck = concept.isCancelled ? TextDecoration.lineThrough : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  concept.label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: concept.isCancelled
                        ? tokens.inkHint
                        : tokens.inkSecondary,
                    decoration: struck,
                  ),
                ),
                const SizedBox(height: 4),
                SaleMethodBadge.ofPayment(concept.type),
                if (transferDetail.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    transferDetail,
                    style: TextStyle(fontSize: 13, color: tokens.inkSecondary),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            formatMoney(concept.amount),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: concept.isCancelled ? tokens.inkHint : tokens.ink,
              decoration: struck,
            ),
          ),
        ],
      ),
    );
  }
}
