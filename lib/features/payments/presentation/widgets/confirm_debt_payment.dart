import 'package:flutter/material.dart';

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
/// owed ([debtPaymentQuestion]). Returns true only when the driver
/// confirms; dismissing it is a cancel.
Future<bool> confirmDebtPayment(
  BuildContext context, {
  required PaymentSplit split,
  required int remaining,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      content: Text(debtPaymentQuestion(split, remaining: remaining)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Confirmar'),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
