import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/domain/models/customer_container_balance.dart';
import 'package:app/features/inventory/domain/models/route_inventory_load.dart';
import 'package:app/features/inventory/domain/models/truck_skeletons.dart';
import 'package:app/features/inventory/domain/return_locks.dart';

/// The inventory of the loose returns (a sale and its rental delivery):
/// a movement that returns a type the customer's active rental lends is
/// refused with [lockedReturnMessage] before anything is written, so the
/// caller's unit of work rolls back whole (S12 b). Everything else goes to
/// [_inner] untouched.
class ReturnLockedInventoryRepository implements InventoryRepository {
  ReturnLockedInventoryRepository(
    this._inner, {
    required LockedReturnTypes lockedTypes,
  }) : _lockedTypes = lockedTypes;

  final InventoryRepository _inner;
  final LockedReturnTypes _lockedTypes;

  @override
  Future<void> recordContainerMovement(ContainerMovement movement) async {
    await ensureNoLockedReturns([movement], _lockedTypes);
    await _inner.recordContainerMovement(movement);
  }

  @override
  Future<void> reverseSaleMovements(String saleId, {required DateTime at}) =>
      _inner.reverseSaleMovements(saleId, at: at);

  @override
  Future<void> reverseRentalDeliveryMovements(
    String rentalDeliveryId, {
    required DateTime at,
  }) => _inner.reverseRentalDeliveryMovements(rentalDeliveryId, at: at);

  @override
  Stream<List<CustomerContainerBalance>> watchContainerBalances(
    String customerId,
  ) => _inner.watchContainerBalances(customerId);

  @override
  Future<List<ContainerMovement>> getVisitMovements(String visitId) =>
      _inner.getVisitMovements(visitId);

  @override
  Future<void> loadRouteInventory(RouteInventoryLoad load) =>
      _inner.loadRouteInventory(load);

  @override
  Future<void> recordRouteReturn(
    String routeInventoryLoadId,
    int returnedQuantity,
  ) => _inner.recordRouteReturn(routeInventoryLoadId, returnedQuantity);

  @override
  Future<List<RouteInventoryLoad>> getRouteLoads(String routeId) =>
      _inner.getRouteLoads(routeId);

  @override
  Stream<List<ContainerType>> watchContainerTypes() =>
      _inner.watchContainerTypes();

  @override
  Stream<TruckSkeletons?> watchTruckSkeletons(DateTime today) =>
      _inner.watchTruckSkeletons(today);

  @override
  Stream<TruckContainers?> watchTruckContainers(
    DateTime today,
    String containerType,
  ) => _inner.watchTruckContainers(today, containerType);

  @override
  Future<String?> todayRouteId(DateTime today) => _inner.todayRouteId(today);
}
