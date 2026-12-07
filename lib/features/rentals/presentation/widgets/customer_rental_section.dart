import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/presentation/failure_message.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/widgets/empty_state.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:app/features/balance_corrections/domain/models/balance_correction.dart';
import 'package:app/features/balance_corrections/presentation/correct_balance.dart';
import 'package:app/features/customers/presentation/providers/customer_count_provider.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/presentation/change_rental_quantity.dart';
import 'package:app/features/rentals/presentation/end_rental.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/rentals/presentation/start_rental.dart';
import 'package:app/features/rentals/presentation/widgets/rental_prepayment_section.dart';
import 'package:app/features/rentals/presentation/widgets/rental_subscription_card.dart';
import 'package:app/features/visits/presentation/providers/visit_repository_provider.dart';

/// The customer's rental and units in favor on their card, with the actions
/// to end it, load its charge day, change how many dispensers it covers
/// (only with rental deliveries on, S14), correct the units in favor (S4),
/// prepay whole periods (only with rental prepayments on, S6, #7),
/// or start one when there is none;
/// an empty state when there is nothing of it. The content of the profile's "Alquiler" tab.
///
/// The start, the ending, the quantity change and the units correction
/// made here are linked to
/// the customer's visit of today when the device has one (S16); otherwise
/// they go without a visit.
class CustomerRentalSection extends ConsumerWidget {
  const CustomerRentalSection({super.key, required this.customerId});

  final String customerId;

  /// The customer's visit of today (its stop), read when the action is
  /// asked for; null when there is none or it cannot be read, so the
  /// action still goes, without a visit.
  Future<String?> _todayVisitId(WidgetRef ref) async {
    try {
      return await ref
          .read(visitRepositoryProvider)
          .todayVisitIdFor(customerId, today: ref.read(clockProvider)());
    } catch (_) {
      return null;
    }
  }

  /// Runs [action] linked to the customer's visit of today, if any.
  Future<void> _inTodayVisit(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function(String? visitId) action,
  ) async {
    final visitId = await _todayVisitId(ref);
    if (!context.mounted) return;
    await action(visitId);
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
    // The quantity travels only with the server deploy (S15).
    final canChangeQuantity = ref.watch(rentalDeliveriesEnabledProvider);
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
              onEnd: (rental) => _inTodayVisit(
                context,
                ref,
                (visitId) => endRental(context, ref, rental, visitId: visitId),
              ),
              onSchedule: (rental) => _schedule(context, ref, rental),
              onChangeQuantity: canChangeQuantity
                  ? (rental) => _inTodayVisit(
                      context,
                      ref,
                      (visitId) => changeRentalQuantity(
                        context,
                        ref,
                        rental,
                        visitId: visitId,
                      ),
                    )
                  : null,
              onCorrectUnits: (u) => _inTodayVisit(
                context,
                ref,
                (visitId) => correctBalance(
                  context,
                  customerId: customerId,
                  initialTarget: BalanceTarget.units,
                  initialProductId: u.productId,
                  visitId: visitId,
                ),
              ),
            ),
          // Its prepayments (S6, #7), only with RENTAL_PREPAYMENTS.
          for (final rental in rentals)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: RentalPrepaymentSection(
                rental: rental,
                visitId: () => _todayVisitId(ref),
              ),
            ),
          if (canStart) ...[
            if (hasCard) const SizedBox(height: 8),
            StartRentalButton(
              onPressed: () => _inTodayVisit(
                context,
                ref,
                (visitId) => startRental(
                  context,
                  ref,
                  customer: customer,
                  offers: offers,
                  visitId: visitId,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
