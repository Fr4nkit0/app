import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/presentation/failure_message.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:app/features/inventory/domain/models/customer_container_balance.dart';
import 'package:app/features/inventory/domain/models/truck_containers.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/usecases/start_rental.usecase.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/rentals/presentation/widgets/change_rental_quantity_sheet.dart';

/// "Cambiar cantidad" (S14, S15): asks with the [ChangeRentalQuantitySheet]
/// and changes how many dispensers [rental] covers. Made in a visit
/// ([visitId], the stop being visited), the dispensers that move now are
/// linked to it; from the profile it is the customer's visit of today, if
/// any (S16). Going down, the
/// dispensers taken back are capped at the custody read before the sheet
/// opens. Going up, the dispensers delivered now need them on today's
/// truck (field test 5, S12); without a count they are blocked (L8).
Future<void> changeRentalQuantity(
  BuildContext context,
  WidgetRef ref,
  CustomerRental rental, {
  String? visitId,
}) async {
  final code = await ref
      .read(rentalRepositoryProvider)
      .rentalContainerType(rental.id);
  final (held, truck) = await (
    _heldDispensers(ref, rental, code),
    _truckDispensers(ref, code),
  ).wait;
  if (!context.mounted) return;
  final choice = await showChangeRentalQuantitySheet(
    context,
    currentQuantity: rental.quantity,
    feePerDispenser: rental.feePerDispenser,
    held: held,
    truck: truck,
  );
  if (choice == null || !context.mounted) return;
  try {
    await ref
        .read(changeRentalQuantityUseCaseProvider)
        .execute(
          rentalId: rental.id,
          quantity: choice.quantity,
          dispensersMoved: choice.dispensersMoved,
          visitId: visitId,
        );
    if (!context.mounted) return;
    TopToast.showSuccess(
      context,
      'Ahora tiene '
      '${StartRentalUseCase.dispensersPhrase(choice.quantity)}. La cuota '
      'nueva corre desde el próximo cobro.',
    );
  } catch (e) {
    if (!context.mounted) return;
    TopToast.showError(
      context,
      failureMessage(e, fallback: 'No se pudo cambiar la cantidad. Reintentá.'),
    );
  }
}

/// The dispensers of [rental]'s type [code] its customer holds; 0 when
/// unknown.
///
/// Listened, not just read: a provider nobody listens to is paused and its
/// stream would never answer.
Future<int> _heldDispensers(
  WidgetRef ref,
  CustomerRental rental,
  String? code,
) async {
  if (code == null) return 0;
  final subscription = ref.listenManual(
    customerContainerBalancesProvider(rental.customerId).future,
    (_, _) {},
  );
  try {
    final balances = await subscription.read();
    return balances
        .where((CustomerContainerBalance b) => b.containerType == code)
        .fold<int>(0, (sum, b) => sum + b.quantity);
  } catch (_) {
    return 0;
  } finally {
    subscription.close();
  }
}

/// The dispensers of type [code] on today's truck (S12); null without a
/// type, a route today, or when the count cannot be read: the sheet then
/// blocks any delivery (L8).
Future<TruckContainers?> _truckDispensers(WidgetRef ref, String? code) async {
  if (code == null) return null;
  final subscription = ref.listenManual(
    truckContainersProvider(code).future,
    (_, _) {},
  );
  try {
    return await subscription.read();
  } catch (_) {
    return null;
  } finally {
    subscription.close();
  }
}
