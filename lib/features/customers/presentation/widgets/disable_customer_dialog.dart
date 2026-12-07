import 'package:flutter/material.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/presentation/failure_message.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:app/features/customers/domain/usecases/disable_customer.usecase.dart';

/// Whether [customerId] may be disabled, checked before the confirmation so
/// the driver is never asked about a disable that cannot happen: a customer
/// who still owes money is not (T6 S5, L8). When not, shows the reason and
/// returns false.
Future<bool> ensureCustomerCanBeDisabled(
  BuildContext context,
  DisableCustomerUseCase disableCustomer,
  String customerId,
) async {
  try {
    await disableCustomer.ensureCanDisable(customerId);
    return true;
  } on ValidationFailure catch (failure) {
    if (context.mounted) {
      TopToast.showWarning(
        context,
        failure.message,
        duration: const Duration(seconds: 4),
      );
    }
    return false;
  } catch (error) {
    if (context.mounted) {
      TopToast.showError(
        context,
        failureMessage(error, fallback: 'No se pudo dar de baja. Reintentá.'),
      );
    }
    return false;
  }
}

/// Asks before disabling [customerName]; only the office can undo it.
/// [hasStopToday] warns that the customer's stop leaves today's route.
/// [hasActiveRental] warns that the disable does not end the customer's
/// rental (S9): the equipment is taken back on its own.
/// Returns true when the driver confirms.
Future<bool> confirmDisableCustomer(
  BuildContext context, {
  required String customerName,
  required bool hasStopToday,
  required bool hasActiveRental,
}) async {
  final disable = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('¿Dar de baja a $customerName?'),
      content: Text(
        'Deja de aparecer en la lista de clientes. '
        'Solo la oficina puede volver a darlo de alta.'
        '${hasStopToday ? '\n\nTiene una parada en la ruta de hoy, que también deja de aparecer.' : ''}'
        '${hasActiveRental ? '\n\nTiene un alquiler activo: la baja no lo cierra. Retirá el equipo aparte.' : ''}',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(dialogContext).colorScheme.error,
            foregroundColor: Theme.of(dialogContext).colorScheme.onError,
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Dar de baja'),
        ),
      ],
    ),
  );
  return disable ?? false;
}
