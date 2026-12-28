import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/payments/presentation/widgets/amount_field.dart';

/// How the line under [MixedAmountFields] reads.
enum MixedAmountStatusTone { neutral, error, success }

/// The cash and transfer parts of a Mixto payment: two amount fields and a
/// status line below them ([status], colored by [statusTone]). Shared by
/// the rental start's first fee and the rental prepayment (field test 8,
/// S4); each caller decides what the line says. A dumb widget.
class MixedAmountFields extends StatelessWidget {
  const MixedAmountFields({
    super.key,
    required this.cash,
    required this.transfer,
    required this.cashKey,
    required this.transferKey,
    required this.status,
    this.statusTone = MixedAmountStatusTone.neutral,
    this.statusKey,
    this.onChanged,
  });

  final TextEditingController cash;
  final TextEditingController transfer;
  final Key cashKey;
  final Key transferKey;
  final String status;
  final MixedAmountStatusTone statusTone;
  final Key? statusKey;
  final VoidCallback? onChanged;

  /// The whole pesos typed in [controller]; 0 while empty or invalid.
  static int partOf(TextEditingController controller) =>
      AmountField.parseAmount(controller.text) ?? 0;

  /// "Cubierto", "Excede el monto" or "Restante: $X" of [total] against the
  /// parts typed.
  static String remainderText(int total, int cash, int transfer) =>
      switch (total - cash - transfer) {
        0 => 'Cubierto',
        < 0 => 'Excede el monto',
        final rest => 'Restante: ${formatMoney(rest)}',
      };

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final tokens = context.marilin;
    final color = switch (statusTone) {
      MixedAmountStatusTone.neutral => null,
      MixedAmountStatusTone.error => Theme.of(context).colorScheme.error,
      MixedAmountStatusTone.success => tokens.vivid(tokens.success),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AmountField(
          key: cashKey,
          label: 'Efectivo',
          controller: cash,
          onChanged: (_) => onChanged?.call(),
        ),
        const SizedBox(height: 8),
        AmountField(
          key: transferKey,
          label: 'Transferencia',
          controller: transfer,
          onChanged: (_) => onChanged?.call(),
        ),
        const SizedBox(height: 4),
        Text(
          status,
          key: statusKey,
          style: textTheme.bodySmall?.copyWith(
            color: color,
            fontWeight: statusTone == MixedAmountStatusTone.neutral
                ? null
                : FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
