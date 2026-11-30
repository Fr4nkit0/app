import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';

/// "Tiene 2 bidones a favor del alquiler. Si los entregás, se registran como
/// entrega de alquiler, no como venta." for [units] above zero.
String unitsInFavorBannerText(int units) => units == 1
    ? 'Tiene 1 bidón a favor del alquiler. Si lo entregás, se registra como '
          'entrega de alquiler, no como venta.'
    : 'Tiene $units bidones a favor del alquiler. Si los entregás, se '
          'registran como entrega de alquiler, no como venta.';

/// Inside a sale, tells the driver that the units in favor of [customerId]
/// are handed over as a rental delivery, not sold (S10). Nothing without
/// units in favor, nor with rental deliveries or the rental subscription
/// off.
class SaleUnitsInFavorBanner extends ConsumerWidget {
  const SaleUnitsInFavorBanner({super.key, required this.customerId});

  final String customerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(rentalDeliveriesEnabledProvider) ||
        !ref.watch(rentalSubscriptionEnabledProvider)) {
      return const SizedBox.shrink();
    }
    final units =
        (ref.watch(customerUnitsInFavorProvider(customerId)).value ?? const [])
            .fold<int>(0, (sum, u) => u.units > 0 ? sum + u.units : sum);
    if (units <= 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: UnitsInFavorInfo(text: unitsInFavorBannerText(units)),
    );
  }
}

/// The compact info box of the banner, in the visit info style; a dumb
/// widget.
class UnitsInFavorInfo extends StatelessWidget {
  const UnitsInFavorInfo({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.marilin.soft(
          MarilinColors.brandBlue.withValues(alpha: 0.12),
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: context.marilin.soft(
            MarilinColors.brandBlue.withValues(alpha: 0.3),
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.info_outline,
            color: MarilinColors.brandBlue,
            size: 16,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 12,
                color: MarilinColors.brandBlue,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
