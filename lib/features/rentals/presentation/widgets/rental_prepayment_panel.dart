import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/rentals/domain/rental_due_dates.dart';
import 'package:app/features/rentals/domain/rental_prepayment_rules.dart';

/// The rental's prepayments (S6, #7): "Pagado hasta dd/MM" and "Próximo
/// vencimiento dd/MM" while something is paid ahead, the "Adelantar
/// cuotas" action ([onPrepay], null hides it) and the prepayments with
/// "Anular" on each one still cancellable ([onCancel], null hides it). A
/// dumb widget.
class RentalPrepaymentPanel extends StatelessWidget {
  const RentalPrepaymentPanel({
    super.key,
    required this.dueDates,
    required this.prepayments,
    this.onPrepay,
    this.onCancel,
  });

  final RentalDueDates dueDates;
  final List<RentalPrepayment> prepayments;
  final VoidCallback? onPrepay;
  final ValueChanged<RentalPrepayment>? onCancel;

  static const prepayKey = Key('rental-prepayment-open');
  static const cancelReasonKey = Key('rental-prepayment-cancel-reason');

  /// "3 cuotas · $129.000 · Efectivo"; a mixed one adds its parts: "2
  /// cuotas · $86.000 · Mixto (Efectivo $50.000 + Transferencia $36.000)".
  static String describe(RentalPrepayment p) {
    final base =
        '${p.periods} ${p.periods == 1 ? 'cuota' : 'cuotas'} · '
        '${formatMoney(p.amount)} · ${p.method.label}';
    if (p.method != RentalPrepaymentMethod.mixed) return base;
    final cash = formatMoney(p.amountIn(RentalPrepaymentMethod.cash));
    final transfer = formatMoney(p.amountIn(RentalPrepaymentMethod.transfer));
    return '$base (Efectivo $cash + Transferencia $transfer)';
  }

  /// "Anulado", "1 de 3 usadas", "Sin sincronizar"; null for a pushed one
  /// with nothing used.
  static String? statusText(RentalPrepayment p) {
    if (p.status == RentalPrepaymentStatus.cancelled) return 'Anulado';
    if (p.consumedPeriods > 0) {
      return '${p.consumedPeriods} de ${p.periods} '
          '${p.consumedPeriods == 1 ? 'usada' : 'usadas'}';
    }
    if (!p.pushed) return 'Sin sincronizar';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final paidUntil = dueDates.paidUntilText;
    final nextDue = dueDates.nextDueText;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (paidUntil != null) ...[
          Row(
            children: [
              Icon(
                Icons.event_available_rounded,
                size: 18,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  paidUntil,
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: context.marilin.ink,
                  ),
                ),
              ),
            ],
          ),
          if (nextDue != null)
            Padding(
              padding: const EdgeInsets.only(left: 26, top: 2),
              child: Text(
                nextDue,
                style: textTheme.bodyMedium?.copyWith(
                  color: context.marilin.inkSecondary,
                ),
              ),
            ),
        ],
        for (final p in prepayments)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Icon(
                  Icons.payments_outlined,
                  size: 18,
                  color: context.marilin.textMuted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        describe(p),
                        style: textTheme.bodyMedium?.copyWith(
                          decoration:
                              p.status == RentalPrepaymentStatus.cancelled
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      if (statusText(p) case final status?)
                        Text(
                          status,
                          style: textTheme.bodySmall?.copyWith(
                            fontSize: 12,
                            color: context.marilin.textMuted,
                          ),
                        ),
                    ],
                  ),
                ),
                if (onCancel case final cancel? when p.canCancel)
                  TextButton(
                    onPressed: () => cancel(p),
                    child: const Text('Anular', style: TextStyle(fontSize: 14)),
                  ),
              ],
            ),
          ),
        if (onPrepay case final prepay?)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: prepayKey,
                onPressed: prepay,
                icon: const Icon(Icons.fast_forward_rounded),
                label: const Text('Adelantar cuotas'),
              ),
            ),
          ),
      ],
    );
  }
}

/// Asks why a prepayment is cancelled; null when the driver goes back. The
/// reason must have 3..500 characters, as the server asks.
Future<String?> showCancelRentalPrepaymentDialog(BuildContext context) =>
    showDialog<String>(
      context: context,
      builder: (_) => const _CancelPrepaymentDialog(),
    );

class _CancelPrepaymentDialog extends StatefulWidget {
  const _CancelPrepaymentDialog();

  @override
  State<_CancelPrepaymentDialog> createState() =>
      _CancelPrepaymentDialogState();
}

class _CancelPrepaymentDialogState extends State<_CancelPrepaymentDialog> {
  final _reason = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _reason.text.trim();
    if (trimmed.length < RentalPrepaymentRules.minReasonLength) {
      setState(() => _error = RentalPrepaymentRules.reasonTooShort);
      return;
    }
    if (trimmed.length > RentalPrepaymentRules.maxReasonLength) {
      setState(() => _error = RentalPrepaymentRules.reasonTooLong);
      return;
    }
    Navigator.of(context).pop(trimmed);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Anular adelanto'),
    content: TextField(
      key: RentalPrepaymentPanel.cancelReasonKey,
      controller: _reason,
      autofocus: true,
      maxLength: RentalPrepaymentRules.maxReasonLength,
      decoration: InputDecoration(labelText: 'Motivo', errorText: _error),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Volver'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Anular adelanto')),
    ],
  );
}
