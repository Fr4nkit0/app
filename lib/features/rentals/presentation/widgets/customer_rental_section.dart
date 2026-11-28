import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/presentation/failure_message.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/rentals/presentation/widgets/end_rental_sheet.dart';
import 'package:app/features/rentals/presentation/widgets/rental_subscription_card.dart';

/// The customer's rental subscription and units in favor on their card,
/// with the action to end it; nothing with the rental subscription off.
class CustomerRentalSection extends ConsumerWidget {
  const CustomerRentalSection({super.key, required this.customerId});

  final String customerId;

  Future<void> _end(
    BuildContext context,
    WidgetRef ref,
    CustomerRental rental,
  ) async {
    final choice = await showEndRentalSheet(
      context,
      productName: rental.productName,
    );
    if (choice == null || !context.mounted) return;
    try {
      await ref
          .read(endRentalUseCaseProvider)
          .execute(
            rentalId: rental.id,
            reason: choice.reason,
            otherText: choice.otherText,
          );
      if (!context.mounted) return;
      TopToast.showSuccess(context, 'Abono dado de baja');
    } catch (e) {
      if (!context.mounted) return;
      TopToast.showError(
        context,
        failureMessage(e, fallback: 'No se pudo dar de baja. Reintentá.'),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(rentalSubscriptionEnabledProvider)) {
      return const SizedBox.shrink();
    }
    final rentals =
        ref.watch(customerActiveRentalsProvider(customerId)).value ??
        const <CustomerRental>[];
    final units =
        ref.watch(customerUnitsInFavorProvider(customerId)).value ?? const [];
    if (rentals.isEmpty && units.every((u) => u.units == 0)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: RentalSubscriptionCard(
        rentals: rentals,
        units: units,
        onEnd: (rental) => _end(context, ref, rental),
      ),
    );
  }
}
