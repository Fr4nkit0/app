import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_formatter.dart';

/// "¿Anotar $6.500 como fiado a Kiosco Norte? Queda debiendo $8.500.": the
/// sentence screen readers get for [confirmCreditSale].
String creditSaleQuestion({
  required int amount,
  required String customerName,
  required int debtAfter,
}) =>
    '¿Anotar ${formatMoney(amount)} como fiado a $customerName? '
    'Queda debiendo ${formatMoney(debtAfter)}.';

/// Asks before saving a sale on credit (fiado): nothing is collected, so a
/// wrong tap on "Fiado" would silently grow the customer's debt. Shows the
/// [amount] first, whose account it goes to, and the debt after it
/// ([previousDebt] plus [amount]). Returns true only when the driver
/// confirms; dismissing it is a cancel.
Future<bool> confirmCreditSale(
  BuildContext context, {
  required int amount,
  required String customerName,
  int previousDebt = 0,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => _CreditSaleDialog(
      amount: amount,
      customerName: customerName,
      debtAfter: previousDebt + amount,
      onAnswer: (answer) => Navigator.of(dialogContext).pop(answer),
    ),
  );
  return confirmed ?? false;
}

class _CreditSaleDialog extends StatelessWidget {
  const _CreditSaleDialog({
    required this.amount,
    required this.customerName,
    required this.debtAfter,
    required this.onAnswer,
  });

  final int amount;
  final String customerName;
  final int debtAfter;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final accent = tokens.warning;

    return AlertDialog(
      icon: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.14),
          shape: BoxShape.circle,
        ),
        child: Icon(Icons.menu_book_rounded, color: accent, size: 28),
      ),
      title: const Text('Confirmar fiado', textAlign: TextAlign.center),
      content: Semantics(
        label: creditSaleQuestion(
          amount: amount,
          customerName: customerName,
          debtAfter: debtAfter,
        ),
        excludeSemantics: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatMoney(amount),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w900,
                color: tokens.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Se anota en la cuenta de $customerName',
              textAlign: TextAlign.center,
              style: tokens.subtitle.copyWith(fontSize: 15),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.info_outline_rounded, size: 18, color: accent),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Queda debiendo ${formatMoney(debtAfter)}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: accent,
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
                child: const Text('Anotar fiado'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
