import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import 'package:app/core/presentation/failure_message.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/domain/custody.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/domain/models/customer_container_balance.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/rentals/presentation/widgets/start_rental_sheet.dart';

/// "Dar de alta el alquiler" (S17 a): asks with the [StartRentalSheet] and
/// starts the rental of [customer], linked to [visitId] when made in a visit.
///
/// The containers the customer can hand back are capped at the custody read
/// before the sheet opens, so what the start leaves cannot be returned. The
/// first fee of each offer is resolved before too, with the customer's
/// price (S9); one that cannot be resolved leaves the system to charge it.
Future<void> startRental(
  BuildContext context,
  WidgetRef ref, {
  required Customer customer,
  required List<RentalOffer> offers,
  String? visitId,
}) async {
  final (containerTypes, balances, fees) = await (
    _readOr(ref, containerTypesProvider.future, const <ContainerType>[]),
    _readOr(
      ref,
      customerContainerBalancesProvider(customer.id).future,
      const <CustomerContainerBalance>[],
    ),
    _firstFees(ref, customer.id, offers),
  ).wait;
  if (!context.mounted) return;
  final choice = await showStartRentalSheet(
    context,
    offers: offers,
    containerTypes: containerTypes,
    custody: custodyByContainerType(balances),
    fees: fees,
  );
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
          returns: choice.returns,
          feePayment: choice.feePayment,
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

/// The first fee of each of [offers] for [customerId], by product id; one
/// that cannot be resolved (or read) is left out: the sheet says the system
/// charges it.
Future<Map<String, int>> _firstFees(
  WidgetRef ref,
  String customerId,
  List<RentalOffer> offers,
) async {
  final fees = await [
    for (final offer in offers)
      _readOr<int?>(
        ref,
        rentalFirstFeeProvider((
          customerId: customerId,
          productId: offer.productId,
        )).future,
        null,
      ),
  ].wait;
  return {for (final (i, offer) in offers.indexed) offer.productId: ?fees[i]};
}

/// The current value of [future], or [fallback] when it cannot be read:
/// the start still opens, without containers to hand back.
///
/// Listened, not just read: a provider nobody listens to is paused and its
/// stream would never answer (from the visit or the sale nothing else
/// watches the custody).
Future<T> _readOr<T>(
  WidgetRef ref,
  ProviderListenable<Future<T>> future,
  T fallback,
) async {
  final subscription = ref.listenManual(future, (_, _) {});
  try {
    return await subscription.read();
  } catch (_) {
    return fallback;
  } finally {
    subscription.close();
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
