import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/presentation/failure_message.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/widgets/empty_state.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:app/features/customers/presentation/providers/customer_count_provider.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/rentals/presentation/start_rental.dart';
import 'package:app/features/rentals/presentation/widgets/end_rental_sheet.dart';
import 'package:app/features/rentals/presentation/widgets/rental_subscription_card.dart';

/// The customer's rental and units in favor on their card, with the actions
/// to end it, load its charge day, or start one when there is none; an
/// empty state when there is nothing of it, nothing with the rental
/// subscription off. The content of the profile's "Alquiler" tab.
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
            dispenserReturned: choice.dispenserReturned,
          );
      if (!context.mounted) return;
      TopToast.showSuccess(context, 'Alquiler dado de baja');
    } catch (e) {
      if (!context.mounted) return;
      TopToast.showError(
        context,
        failureMessage(e, fallback: 'No se pudo dar de baja. Reintentá.'),
      );
    }
  }

  /// "Cargar día de cobro" (S17 b): the day the customer pays, around
  /// today; a day of today or before is charged right away by the server.
  Future<void> _schedule(
    BuildContext context,
    WidgetRef ref,
    CustomerRental rental,
  ) async {
    final now = ref.read(clockProvider)();
    final today = DateTime(now.year, now.month, now.day);
    final day = await showDatePicker(
      context: context,
      initialDate: today,
      firstDate: today.subtract(const Duration(days: 31)),
      lastDate: today.add(const Duration(days: 31)),
      helpText: 'Día de cobro',
    );
    if (day == null || !context.mounted) return;
    try {
      await ref
          .read(scheduleRentalUseCaseProvider)
          .execute(rentalId: rental.id, chargeOn: day);
      if (!context.mounted) return;
      TopToast.showSuccess(context, 'Día de cobro cargado');
    } catch (e) {
      if (!context.mounted) return;
      TopToast.showError(
        context,
        failureMessage(e, fallback: 'No se pudo cargar el día. Reintentá.'),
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
    final offers =
        ref.watch(rentalOffersProvider).value ?? const <RentalOffer>[];
    final customer = ref.watch(customerByIdProvider(customerId)).value;
    final canStart = rentals.isEmpty && offers.isNotEmpty && customer != null;
    final hasCard = rentals.isNotEmpty || units.any((u) => u.units != 0);
    if (!hasCard && !canStart) {
      return const EmptyState(
        icon: Icons.autorenew,
        title: 'Sin alquiler',
        message:
            'Este cliente no tiene un alquiler activo ni unidades a favor.',
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasCard)
            RentalSubscriptionCard(
              rentals: rentals,
              units: units,
              onEnd: (rental) => _end(context, ref, rental),
              onSchedule: (rental) => _schedule(context, ref, rental),
            ),
          if (canStart) ...[
            if (hasCard) const SizedBox(height: 8),
            StartRentalButton(
              onPressed: () =>
                  startRental(context, ref, customer: customer, offers: offers),
            ),
          ],
        ],
      ),
    );
  }
}
