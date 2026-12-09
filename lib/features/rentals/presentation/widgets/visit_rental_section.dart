import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/domain/rental_summary.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/rentals/presentation/start_rental.dart';
import 'package:app/features/rentals/presentation/widgets/rental_prepayment_section.dart';
import 'package:app/features/rentals/presentation/widgets/rental_summary_label.dart';

/// The rental of the visited customer: the summary when they hold an active
/// rental (S16 a) with its prepayments (S6, #7), otherwise the action to start one while the visit is open
/// (S17 a).
class VisitRentalSection extends ConsumerWidget {
  const VisitRentalSection({
    super.key,
    required this.customer,
    required this.debt,
    required this.visitId,
    required this.isDone,
  });

  final Customer customer;

  /// The customer account balance; only above zero it is debt.
  final int debt;

  /// The stop being visited; a rental started here is linked to its visit.
  final String visitId;

  /// A closed visit offers no start.
  final bool isDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rentals = ref.watch(customerActiveRentalsProvider(customer.id)).value;
    if (rentals == null) return const SizedBox.shrink();
    if (rentals.isEmpty) {
      if (isDone) return const SizedBox.shrink();
      final offers =
          ref.watch(rentalOffersProvider).value ?? const <RentalOffer>[];
      if (offers.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: StartRentalButton(
          onPressed: () => startRental(
            context,
            ref,
            customer: customer,
            offers: offers,
            visitId: visitId,
          ),
        ),
      );
    }
    final units =
        ref
            .watch(customerUnitsInFavorProvider(customer.id))
            .value
            ?.fold<int>(0, (sum, u) => sum + u.units) ??
        0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RentalSummaryLabel(
            text: rentalSummaryText(units: units, debt: debt),
            fontSize: 14,
          ),
          // Its prepayments (S6, #7), only with RENTAL_PREPAYMENTS; a closed
          // visit takes no new one.
          for (final rental in rentals)
            RentalPrepaymentSection(
              rental: rental,
              visitId: () async => visitId,
              canPrepay: !isDone,
            ),
        ],
      ),
    );
  }
}
