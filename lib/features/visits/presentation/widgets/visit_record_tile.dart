import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';

/// A payment or a container return recorded in the visit, listed in its
/// REGISTRO section next to the sales.
class VisitRecordTile extends StatelessWidget {
  const VisitRecordTile({
    super.key,
    required this.icon,
    required this.title,
    required this.detail,
    this.amount,
    this.statusLabel,
    this.badge,
    this.syncStatus,
    this.action,
    this.accentColor,
    this.backgroundColor,
  });

  final IconData icon;
  final String title;
  final String detail;

  /// Formatted amount shown on the right, when the record has one.
  final String? amount;

  /// Shown for a record that no longer counts (a cancelled payment or
  /// return); its amount, or its detail when it has none, is struck
  /// through.
  final String? statusLabel;

  /// Shown under the detail, before the status, e.g. a sale's
  /// [SaleMethodBadge].
  final Widget? badge;

  /// Whether the record still has to reach the server, below it on the
  /// left like on a sale.
  final Widget? syncStatus;

  /// What the driver can do with the record, below it on the right.
  final Widget? action;

  /// Colors the icon and the border of a record that must stand out, e.g.
  /// an absent or rescheduled visit (field-test-7 S1); brandBlue and the
  /// neutral border otherwise.
  final Color? accentColor;

  /// The card's wash for a record that must stand out; the surface
  /// otherwise.
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final isVoid = statusLabel != null;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: backgroundColor ?? context.marilin.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: accentColor?.withValues(alpha: 0.45) ?? context.marilin.border,
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            children: [
              Icon(
                icon,
                color: accentColor ?? MarilinColors.brandBlue,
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
                        color: context.marilin.ink,
                      ),
                    ),
                    if (detail.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        detail,
                        style: TextStyle(
                          fontSize: 13,
                          color: context.marilin.inkSecondary,
                          height: 1.3,
                          decoration: isVoid && amount == null
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                    ],
                    if (badge != null || statusLabel != null) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          ?badge,
                          if (statusLabel != null)
                            RecordStatusBadge(label: statusLabel!),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (amount != null) ...[
                const SizedBox(width: 12),
                Text(
                  amount!,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: statusLabel == null
                        ? context.marilin.ink
                        : context.marilin.inkHint,
                    decoration: statusLabel == null
                        ? null
                        : TextDecoration.lineThrough,
                  ),
                ),
              ],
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

/// Marks a sale or payment that no longer counts.
class RecordStatusBadge extends StatelessWidget {
  const RecordStatusBadge({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: context.marilin.soft(
          MarilinColors.destructive.withValues(alpha: 0.12),
        ),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w900,
          color: context.marilin.vivid(MarilinColors.destructive),
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

/// How a sale was paid, as its REGISTRO card shows it: "EFECTIVO",
/// "TRANSFERENCIA", "FIADO", "MIXTO" or "RUTA".
///
/// A paid sale shows no badge: how the money came in belongs on its cobro
/// ([SaleMethodBadge.ofPayment]); only a fiado sale, which has no cobro,
/// carries its method ([showsOnSale]).
class SaleMethodBadge extends StatelessWidget {
  const SaleMethodBadge({super.key, required this.method});

  /// The badge of a cobro paid with [type].
  SaleMethodBadge.ofPayment(PaymentType type, {super.key})
    : method = switch (type) {
        PaymentType.cash => PaymentMethod.cash,
        PaymentType.transfer => PaymentMethod.transfer,
        PaymentType.credit => PaymentMethod.credit,
      };

  /// Whether a sale paid with [method] shows its badge on the sale card.
  static bool showsOnSale(PaymentMethod? method) =>
      method == PaymentMethod.credit;

  final PaymentMethod method;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final (text, color, background) = switch (method) {
      PaymentMethod.cash => (
        'EFECTIVO',
        tokens.vivid(MarilinColors.success),
        tokens.soft(MarilinColors.success.withValues(alpha: 0.12)),
      ),
      PaymentMethod.transfer => (
        'TRANSFERENCIA',
        tokens.inkSecondary,
        tokens.soft(MarilinColors.brandNavy.withValues(alpha: 0.08)),
      ),
      PaymentMethod.credit => (
        'FIADO',
        tokens.vivid(MarilinColors.accent),
        tokens.soft(MarilinColors.accent.withValues(alpha: 0.12)),
      ),
      PaymentMethod.mixed => (
        'MIXTO',
        tokens.vivid(MarilinColors.brandBlue),
        tokens.soft(MarilinColors.brandBlue.withValues(alpha: 0.12)),
      ),
      PaymentMethod.route => ('RUTA', tokens.ink, tokens.fill),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w900,
          color: color,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}
