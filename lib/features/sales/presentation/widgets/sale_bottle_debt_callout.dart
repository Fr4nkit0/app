import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/sales/domain/models/sale_draft_state.dart';

/// The bidones the sale leaves the customer owing: the units every rental
/// product goes below zero after it (S6 D5), added up; 0 when none.
int unitsOwedTotal(SaleDraftState draft) => draft.unitsInFavorAfter.values.fold(
  0,
  (sum, units) => units < 0 ? sum - units : sum,
);

/// "El cliente quedará debiendo 3 bidones de agua. Se descontarán en el
/// ciclo del mes siguiente." for [units] above zero.
String bottleDebtCalloutText(int units) =>
    'El cliente quedará debiendo '
    '${units == 1 ? '1 bidón' : '$units bidones'} de agua. '
    'Se descontarán en el ciclo del mes siguiente.';

/// Warns the driver that the sale leaves the customer owing [units] bidones,
/// discounted in the next month's cycle (S6, field-test-8). Nothing at zero
/// or below. Presentational: the caller works out [units].
class SaleBottleDebtCallout extends StatelessWidget {
  const SaleBottleDebtCallout({super.key, required this.units});

  final int units;

  @override
  Widget build(BuildContext context) {
    if (units <= 0) return const SizedBox.shrink();
    final warning = context.marilin.warning;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.marilin.soft(warning.withValues(alpha: 0.12)),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: context.marilin.soft(warning.withValues(alpha: 0.4)),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, color: warning, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              bottleDebtCalloutText(units),
              style: TextStyle(
                fontSize: 13,
                color: context.marilin.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
