import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/models/units_in_favor.dart';
import 'package:app/features/rentals/domain/rental_summary.dart';

/// The customer's active rentals ("Alquiler del dispenser") and units in
/// favor (S12, S13, S16 b). Shows nothing when there is neither.
class RentalSubscriptionCard extends StatelessWidget {
  const RentalSubscriptionCard({
    super.key,
    required this.rentals,
    required this.units,
    required this.onEnd,
    this.onSchedule,
    this.onChangeQuantity,
    this.onCorrectUnits,
  });

  final List<CustomerRental> rentals;
  final List<UnitsInFavor> units;

  /// The driver asks to end [rental].
  final ValueChanged<CustomerRental> onEnd;

  /// The driver asks to load the charge day of an undated [rental]
  /// ("Cargar día de cobro", S17 b); null hides the action.
  final ValueChanged<CustomerRental>? onSchedule;

  /// The driver asks to change how many dispensers [rental] covers
  /// ("Cambiar cantidad", S14); null hides the action.
  final ValueChanged<CustomerRental>? onChangeQuantity;

  /// The driver asks to correct the units in favor ("Corregir bidones a
  /// favor", S4), opened on the first product with units; null hides the
  /// action, and so does having no units rows.
  final ValueChanged<UnitsInFavor>? onCorrectUnits;

  static const title = 'Alquiler del dispenser';

  /// "Activo · Próximo cobro 05/12"; without a charge day yet,
  /// "Sin día de cobro".
  static String statusText(CustomerRental rental) {
    if (!rental.hasChargeDate) return 'Sin día de cobro';
    final next = rental.nextChargeOn!;
    return 'Activo · Próximo cobro '
        '${next.substring(8, 10)}/${next.substring(5, 7)}';
  }

  /// What the driver should find out when the charge day is missing; null
  /// otherwise.
  static String? missingDateHint(CustomerRental rental) =>
      rental.hasChargeDate ? null : 'Preguntar qué día paga el alquiler';

  /// "Cuota $43.000", the whole fee; with more than one dispenser (S14)
  /// "3 dispensers · Cuota $129.000". Null with one and no fee.
  static String? feeText(CustomerRental rental) {
    final fee = rental.fee == null ? null : 'Cuota ${formatMoney(rental.fee!)}';
    if (rental.quantity <= 1) return fee;
    final dispensers = '${rental.quantity} dispensers';
    return fee == null ? dispensers : '$dispensers · $fee';
  }

  /// "Día de cobro 5"; null while undated.
  static String? chargeDayText(CustomerRental rental) =>
      rental.chargeDay == null ? null : 'Día de cobro ${rental.chargeDay}';

  /// "05/11/2026 · $43.000".
  static String chargeText(RentalCharge charge) {
    final d = charge.periodStart;
    return '${d.substring(8, 10)}/${d.substring(5, 7)}/${d.substring(0, 4)} · '
        '${formatMoney(charge.amount)}';
  }

  /// "4 bidones a favor", or "Debe 1 bidón" below zero.
  static String unitsText(UnitsInFavor u) => bidonesPhrase(u.units) ?? '';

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
                      title,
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
                  statusText(rental),
                  style: textTheme.bodyMedium?.copyWith(
                    color: context.marilin.inkSecondary,
                  ),
                ),
              ),
              if (feeText(rental) != null || chargeDayText(rental) != null)
                Padding(
                  padding: const EdgeInsets.only(left: 26, top: 2),
                  child: Wrap(
                    spacing: 12,
                    children: [
                      for (final term in [
                        ?feeText(rental),
                        ?chargeDayText(rental),
                      ])
                        Text(
                          term,
                          style: textTheme.bodyMedium?.copyWith(
                            color: context.marilin.inkSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
              if (rental.lastCharges.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 26, top: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Últimos cobros',
                        style: textTheme.labelMedium?.copyWith(
                          color: context.marilin.textMuted,
                        ),
                      ),
                      for (final charge in rental.lastCharges)
                        Text(chargeText(charge), style: textTheme.bodySmall),
                    ],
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
            if (onSchedule case final schedule?)
              for (final rental in rentals)
                if (!rental.hasChargeDate)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => schedule(rental),
                        icon: const Icon(Icons.event_rounded),
                        label: const Text('Cargar día de cobro'),
                      ),
                    ),
                  ),
            if (onChangeQuantity case final change?)
              for (final rental in rentals)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => change(rental),
                      icon: const Icon(Icons.exposure_rounded),
                      label: Text(
                        rentals.length > 1
                            ? 'Cambiar cantidad (${rental.productName})'
                            : 'Cambiar cantidad',
                      ),
                    ),
                  ),
                ),
            if (onCorrectUnits case final correct? when units.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => correct(shown.firstOrNull ?? units.first),
                    icon: const Icon(Icons.edit_note_rounded),
                    label: const Text('Corregir bidones a favor'),
                  ),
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
                          ? 'Dar de baja el alquiler (${rental.productName})'
                          : 'Dar de baja el alquiler',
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
