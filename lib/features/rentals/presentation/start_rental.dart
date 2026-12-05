import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import 'package:app/core/presentation/failure_message.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/domain/custody.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/domain/models/customer_container_balance.dart';
import 'package:app/features/inventory/domain/models/truck_containers.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/presentation/widgets/confirm_debt_payment.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/domain/usecases/start_rental.usecase.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/rentals/presentation/widgets/start_rental_sheet.dart';

/// Customers whose start is in flight, per widget that asked for it: a
/// second tap while one runs is ignored, so it opens one sheet and records
/// one start (S10). Kept per widget so a widget disposed mid-start (its
/// sheet never answered) locks nobody out of the next screen.
final _startsInFlight = Expando<Set<String>>('startsInFlight');

/// "Alquiler dado de alta. Dejaste 2 bidones; quedan 2 a favor.": what the
/// start [result] left; each part is left out at 0.
String rentalStartedMessage(RentalStartResult result) {
  String bidones(int n) => n == 1 ? '1 bidón' : '$n bidones';
  final left = result.bidonesLeft;
  final inFavor = result.unitsInFavor;
  final leftPart = left > 0 ? 'Dejaste ${bidones(left)}' : null;
  final favorPart = inFavor > 0
      ? '${inFavor == 1 ? 'queda' : 'quedan'} $inFavor a favor'
      : null;
  return switch ((leftPart, favorPart)) {
    (null, null) => 'Alquiler dado de alta',
    (final l?, null) => 'Alquiler dado de alta. $l.',
    (null, final f?) =>
      'Alquiler dado de alta. ${f[0].toUpperCase()}${f.substring(1)}.',
    (final l?, final f?) => 'Alquiler dado de alta. $l; $f.',
  };
}

/// "Dar de alta el alquiler" (S17 a): asks with the [StartRentalSheet] and
/// starts the rental of [customer], linked to [visitId] when made in a visit.
/// While one start of [customer] is in flight from the same widget, another
/// call does nothing.
///
/// The containers the customer can hand back are capped at the custody read
/// before the sheet opens, so what the start leaves cannot be returned. The
/// first fee of each offer is resolved before too, with the customer's
/// price (S9); one that cannot be resolved leaves the system to charge it.
/// A first fee paid now is confirmed before the start is saved (S4).
Future<void> startRental(
  BuildContext context,
  WidgetRef ref, {
  required Customer customer,
  required List<RentalOffer> offers,
  String? visitId,
}) async {
  final inFlight = _startsInFlight[ref] ??= <String>{};
  if (!inFlight.add(customer.id)) return;
  try {
    await _startRental(
      context,
      ref,
      customer: customer,
      offers: offers,
      visitId: visitId,
    );
  } finally {
    inFlight.remove(customer.id);
  }
}

Future<void> _startRental(
  BuildContext context,
  WidgetRef ref, {
  required Customer customer,
  required List<RentalOffer> offers,
  String? visitId,
}) async {
  final (containerTypes, balances, fees, truck) = await (
    _readOr(ref, containerTypesProvider.future, const <ContainerType>[]),
    _readOr(
      ref,
      customerContainerBalancesProvider(customer.id).future,
      const <CustomerContainerBalance>[],
    ),
    _firstFees(ref, customer.id, offers),
    _truckDispensers(ref, offers),
  ).wait;
  if (!context.mounted) return;
  final choice = await showStartRentalSheet(
    context,
    offers: offers,
    containerTypes: containerTypes,
    custody: custodyByContainerType(balances),
    fees: fees,
    truck: truck,
    // More than one dispenser needs the server deploy (S15).
    quantityEnabled: ref.read(rentalDeliveriesEnabledProvider),
  );
  if (choice == null || !context.mounted) return;
  // Paid now, the first fee asks like any debt payment (S1, S4); the rest
  // of the fee stays owed.
  if (choice.feePayment case final payment?) {
    final fee = (fees[choice.productId] ?? 0) * choice.quantity;
    final confirmed = await confirmDebtPayment(
      context,
      split: payment,
      remaining: fee - payment.total,
    );
    if (!confirmed || !context.mounted) return;
  }
  try {
    final result = await ref
        .read(startRentalUseCaseProvider)
        .execute(
          customer: customer,
          productId: choice.productId,
          quantity: choice.quantity,
          dispensersDelivered: choice.dispensersDelivered,
          bidones: choice.bidones,
          visitId: visitId,
          returns: choice.returns,
          feePayment: choice.feePayment,
        );
    if (!context.mounted) return;
    TopToast.showSuccess(context, rentalStartedMessage(result));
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

/// The dispensers on today's truck, by the container code of each of
/// [offers] (S13); a code without a route today (or that cannot be read)
/// is left out: the sheet shows no count and blocks delivering one (L8).
Future<Map<String, TruckContainers>> _truckDispensers(
  WidgetRef ref,
  List<RentalOffer> offers,
) async {
  final codes = {for (final offer in offers) ?offer.containerType}.toList();
  final counts = await [
    for (final code in codes)
      _readOr<TruckContainers?>(
        ref,
        truckContainersProvider(code).future,
        null,
      ),
  ].wait;
  return {for (final (i, code) in codes.indexed) code: ?counts[i]};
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
