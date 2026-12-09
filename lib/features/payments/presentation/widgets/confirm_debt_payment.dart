import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';

/// "¿Registrar cobro de $40.000 en efectivo? Queda debiendo $3.000.": the
/// amount of [split], how it is paid (cash, transfer, or both parts when
/// mixed) and the debt [remaining] after it ("Salda la deuda." at 0).
String debtPaymentQuestion(PaymentSplit split, {required int remaining}) {
  final method = switch ((split.cash, split.transfer)) {
    (_, 0) => 'en efectivo',
    (0, _) => 'por transferencia',
    (final cash, final transfer) =>
      '(${formatMoney(cash)} en efectivo y ${formatMoney(transfer)} por '
          'transferencia)',
  };
  final left = remaining > 0
      ? 'Queda debiendo ${formatMoney(remaining)}.'
      : 'Salda la deuda.';
  return '¿Registrar cobro de ${formatMoney(split.total)} $method? $left';
}

/// Asks before saving a debt payment of [split] that leaves [remaining]
/// owed: the amount first, how it is paid, and whether it settles the debt.
/// Screen readers get [debtPaymentQuestion]. Returns true only when the
/// driver confirms; dismissing it is a cancel.
Future<bool> confirmDebtPayment(
  BuildContext context, {
  required PaymentSplit split,
  required int remaining,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => _DebtPaymentDialog(
      split: split,
      remaining: remaining,
      onAnswer: (answer) => Navigator.of(dialogContext).pop(answer),
    ),
  );
  return confirmed ?? false;
}

class _DebtPaymentDialog extends StatelessWidget {
  const _DebtPaymentDialog({
    required this.split,
    required this.remaining,
    required this.onAnswer,
  });

  final PaymentSplit split;
  final int remaining;
  final ValueChanged<bool> onAnswer;

  String get _method => switch ((split.cash, split.transfer)) {
    (_, 0) => 'En efectivo',
    (0, _) => 'Por transferencia',
    (final cash, final transfer) =>
      '${formatMoney(cash)} en efectivo + ${formatMoney(transfer)} por '
          'transferencia',
  };

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final settles = remaining <= 0;
    final statusColor = settles ? tokens.success : tokens.warning;

    return AlertDialog(
      icon: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: tokens.brandBlue.withValues(alpha: 0.14),
          shape: BoxShape.circle,
        ),
        child: Icon(Icons.payments_rounded, color: tokens.brandBlue, size: 28),
      ),
      title: const Text('Confirmar cobro', textAlign: TextAlign.center),
      content: Semantics(
        label: debtPaymentQuestion(split, remaining: remaining),
        excludeSemantics: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatMoney(split.total),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w900,
                color: tokens.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _method,
              textAlign: TextAlign.center,
              style: tokens.subtitle.copyWith(fontSize: 15),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    settles
                        ? Icons.check_circle_rounded
                        : Icons.info_outline_rounded,
                    size: 18,
                    color: statusColor,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      settles
                          ? 'Salda la deuda'
                          : 'Queda debiendo ${formatMoney(remaining)}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: statusColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      actions: [
        Row(
          children: [
            Expanded(
              child: TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: () => onAnswer(false),
                child: const Text('Cancelar'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: () => onAnswer(true),
                child: const Text('Confirmar'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
