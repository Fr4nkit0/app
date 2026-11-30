import 'package:app/core/errors/domain_failure.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';

/// The container types [customerId] cannot hand back with a loose return
/// (a return dialog or a sale): the ones an active rental lends them, the
/// Frío y Calor dispenser, which only comes back with the ending (S12 b).
typedef LockedReturnTypes = Future<Set<String>> Function(String customerId);

/// No type is locked.
Future<Set<String>> noLockedReturnTypes(String customerId) async => const {};

/// Next to a locked type in a return dialog.
const lockedReturnHint = 'Se devuelve con la baja del alquiler';

/// Why a loose return of a locked type is refused.
const lockedReturnMessage =
    'El dispenser del alquiler se devuelve con la baja del alquiler.';

/// Throws [ValidationFailure] ([lockedReturnMessage]) when one of
/// [movements] returns a container type that [locked] lists for its
/// customer. Reads the locks only when something is returned.
Future<void> ensureNoLockedReturns(
  Iterable<ContainerMovement> movements,
  LockedReturnTypes locked,
) async {
  final locksByCustomer = <String, Set<String>>{};
  for (final movement in movements) {
    if (movement.returnedQuantity <= 0) continue;
    final types = locksByCustomer[movement.customerId] ??= await locked(
      movement.customerId,
    );
    if (types.contains(movement.containerType)) {
      throw const ValidationFailure(lockedReturnMessage);
    }
  }
}
