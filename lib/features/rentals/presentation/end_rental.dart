import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/presentation/failure_message.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/rentals/presentation/widgets/end_rental_sheet.dart';

/// "Dar de baja el alquiler": asks with the [EndRentalSheet] and ends
/// [rental]. Made in a visit ([visitId], the stop being visited), the
/// ending and its dispenser return are linked to it (S12 d); from the
/// profile it is the customer's visit of today, if any (S16).
Future<void> endRental(
  BuildContext context,
  WidgetRef ref,
  CustomerRental rental, {
  String? visitId,
}) async {
  final choice = await showEndRentalSheet(
    context,
    productName: rental.productName,
    quantity: rental.quantity,
  );
  if (choice == null || !context.mounted) return;
  try {
    await ref
        .read(endRentalUseCaseProvider)
        .execute(
          rentalId: rental.id,
          reason: choice.reason,
          otherText: choice.otherText,
          dispensersReturned: choice.dispensersReturned,
          visitId: visitId,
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
