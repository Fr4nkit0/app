import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/rentals/presentation/start_rental.dart';

/// "Dar de alta el alquiler" inside a sale: the sale's [customer] holds no
/// active rental and there are rental offers, so the driver can start one
/// without leaving the sale; linked to [visitId] when the sale comes from a
/// visit. Nothing otherwise, nor with the rental subscription off.
class SaleRentalSection extends ConsumerWidget {
  const SaleRentalSection({super.key, required this.customer, this.visitId});

  final Customer customer;
  final String? visitId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(rentalSubscriptionEnabledProvider)) {
      return const SizedBox.shrink();
    }
    final rentals = ref.watch(customerActiveRentalsProvider(customer.id)).value;
    if (rentals == null || rentals.isNotEmpty) return const SizedBox.shrink();
    final offers =
        ref.watch(rentalOffersProvider).value ?? const <RentalOffer>[];
    if (offers.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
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
}
