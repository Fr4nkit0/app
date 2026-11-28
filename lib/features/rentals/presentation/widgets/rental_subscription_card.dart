import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/models/units_in_favor.dart';

/// The customer's active rental subscriptions and units in favor (S12,
/// S13). Shows nothing when there is neither.
class RentalSubscriptionCard extends StatelessWidget {
  const RentalSubscriptionCard({
    super.key,
    required this.rentals,
    required this.units,
    required this.onEnd,
  });

  final List<CustomerRental> rentals;
  final List<UnitsInFavor> units;

  /// The driver asks to end [rental].
  final ValueChanged<CustomerRental> onEnd;

  /// "Abono activo · próximo cargo 05/12"; without a charge day yet (the
  /// admin sets it on the web), "Abono activo · sin fecha de cobro".
  static String statusText(CustomerRental rental) {
    if (!rental.hasChargeDate) return 'Abono activo · sin fecha de cobro';
    final next = rental.nextChargeOn!;
    return 'Abono activo · próximo cargo '
        '${next.substring(8, 10)}/${next.substring(5, 7)}';
  }

  /// What the driver should find out when the charge day is missing; null
  /// otherwise.
  static String? missingDateHint(CustomerRental rental) =>
      rental.hasChargeDate ? null : 'Preguntar qué día paga el abono';

  /// "4 Bidón 20L a favor", or "Debe 1 Bidón 20L" below zero.
  static String unitsText(UnitsInFavor u) => u.units > 0
      ? '${u.units} ${u.productName} a favor'
      : 'Debe ${-u.units} ${u.productName}';

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final u in units)
        if (u.units != 0) u,
    ];
    if (rentals.isEmpty && shown.isEmpty) return const SizedBox.shrink();
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final rental in rentals) ...[
              Row(
                children: [
                  Icon(
                    Icons.autorenew_rounded,
                    size: 18,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      statusText(rental),
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: context.marilin.ink,
                      ),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: 26, top: 2),
                child: Text(
                  rental.productName,
                  style: textTheme.bodySmall?.copyWith(
                    color: context.marilin.textMuted,
                  ),
                ),
              ),
              if (missingDateHint(rental) case final hint?)
                Padding(
                  padding: const EdgeInsets.only(left: 26, top: 4),
                  child: Row(
                    children: [
                      Icon(
                        Icons.help_outline_rounded,
                        size: 16,
                        color: scheme.tertiary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          hint,
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.tertiary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            for (final u in shown)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.inventory_2_outlined,
                      size: 18,
                      color: context.marilin.textMuted,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(unitsText(u), style: textTheme.bodyMedium),
                    ),
                  ],
                ),
              ),
            for (final rental in rentals)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => onEnd(rental),
                    icon: const Icon(Icons.cancel_outlined),
                    label: Text(
                      rentals.length > 1
                          ? 'Dar de baja el abono (${rental.productName})'
                          : 'Dar de baja el abono',
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
