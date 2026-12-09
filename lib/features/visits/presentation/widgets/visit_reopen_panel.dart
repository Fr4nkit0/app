import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';

/// A stop closed today as Ausente or Sin pedido whose customer showed up
/// later (S3, #11): says how it was closed and, once reopened, offers the
/// operations that turn the visit into a delivered one.
class VisitReopenPanel extends StatelessWidget {
  const VisitReopenPanel({
    super.key,
    required this.previousOutcome,
    required this.isReopened,
    required this.onReopen,
    required this.onSell,
    required this.onReturn,
    this.onCollect,
  });

  /// The outcome the visit was closed with, e.g. "Ausente".
  final String previousOutcome;

  /// The driver already reopened it: the operations show instead of the
  /// reopen action.
  final bool isReopened;

  final VoidCallback onReopen;
  final VoidCallback onSell;
  final VoidCallback onReturn;

  /// Collects debt; null hides it (the customer owes nothing).
  final VoidCallback? onCollect;

  @override
  Widget build(BuildContext context) {
    final ink = context.marilin.inkSecondary;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.marilin.soft(
          MarilinColors.brandBlue.withValues(alpha: 0.08),
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: MarilinColors.brandBlue.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.history_rounded, size: 18, color: ink),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Estaba como $previousOutcome',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: context.marilin.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            isReopened
                ? 'Registrá la venta, el cobro o el retorno: la visita '
                      'pasa a Entregado.'
                : 'Si el cliente apareció, reabrí la visita para registrar '
                      'la venta, el cobro o el retorno.',
            style: TextStyle(fontSize: 13, color: ink),
          ),
          const SizedBox(height: 12),
          if (!isReopened)
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: onReopen,
                icon: const Icon(Icons.lock_open_rounded, size: 18),
                label: const Text('Reabrir visita'),
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: onSell,
                  icon: const Icon(Icons.shopping_cart_outlined, size: 18),
                  label: const Text('Vender'),
                ),
                if (onCollect != null)
                  OutlinedButton.icon(
                    onPressed: onCollect,
                    icon: const Icon(Icons.payments_outlined, size: 18),
                    label: const Text('Cobrar'),
                  ),
                OutlinedButton.icon(
                  onPressed: onReturn,
                  icon: const Icon(Icons.inventory_2_outlined, size: 18),
                  label: const Text('Retorno'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
