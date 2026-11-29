import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/presentation/failure_message.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/rentals/presentation/widgets/start_rental_sheet.dart';

/// "Dar de alta el alquiler" (S17 a): asks with the [StartRentalSheet] and
/// starts the rental of [customer], linked to [visitId] when made in a visit.
Future<void> startRental(
  BuildContext context,
  WidgetRef ref, {
  required Customer customer,
  required List<RentalOffer> offers,
  String? visitId,
}) async {
  final choice = await showStartRentalSheet(context, offers: offers);
  if (choice == null || !context.mounted) return;
  try {
    await ref
        .read(startRentalUseCaseProvider)
        .execute(
          customer: customer,
          productId: choice.productId,
          dispenserDelivered: choice.dispenserDelivered,
          bidones: choice.bidones,
          visitId: visitId,
        );
    if (!context.mounted) return;
    TopToast.showSuccess(context, 'Alquiler dado de alta');
  } catch (e) {
    if (!context.mounted) return;
    TopToast.showError(
      context,
      failureMessage(e, fallback: 'No se pudo dar de alta. Reintentá.'),
    );
  }
}

/// The action that opens [startRental]; a dumb button.
class StartRentalButton extends StatelessWidget {
  const StartRentalButton({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: OutlinedButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.add_circle_outline_rounded),
      label: const Text('Dar de alta el alquiler'),
    ),
  );
}
