import 'package:uuid/uuid.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/products/data/repositories/product.repository.dart';
import 'package:app/features/rentals/data/repositories/rental.repository.dart';
import 'package:app/features/rentals/domain/models/rental_delivery.dart';
import 'package:app/features/rentals/domain/usecases/register_rental_delivery.usecase.dart';
import 'package:app/features/rentals/domain/rental_dates.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';

String _uuidV4() => const Uuid().v4();

/// The driver starts a customer's rental from the app (S17 a), in one unit
/// of work: the active rental (started today, first charge the same day next
/// month) with its start queued for the server, the included units credited
/// in favor, the dispenser as a normal DELIVERED container movement, and
/// the bidones left now as a normal sale whose lines are all prepaid (it
/// charges nothing and consumes the units just credited). The first fee is
/// charged by the server and arrives with the next pull.
///
/// With rental deliveries on ([registerDelivery] set), those bidones are a
/// rental delivery instead of a $0 sale (S1): they travel as their own
/// `rental_deliveries` record, not with the start.
///
/// The containers the customer hands back at the start (S6 a) go as the
/// returned quantity of the start's movement of the same type, or as a
/// movement of their own with nothing delivered, linked to the same visit.
class StartRentalUseCase {
  StartRentalUseCase(
    this._rentals, {
    required InventoryRepository inventory,
    required ProductRepository products,
    required RegisterSaleUseCase registerSale,
    RegisterRentalDeliveryUseCase? registerDelivery,
    required TransactionRunner transaction,
    DateTime Function()? now,
    String Function() newId = _uuidV4,
  }) : _inventory = inventory,
       _products = products,
       _registerSale = registerSale,
       _registerDelivery = registerDelivery,
       _transaction = transaction,
       _now = now ?? DateTime.now,
       _newId = newId;

  final RentalRepository _rentals;
  final InventoryRepository _inventory;
  final ProductRepository _products;
  final RegisterSaleUseCase _registerSale;
  final RegisterRentalDeliveryUseCase? _registerDelivery;
  final TransactionRunner _transaction;
  final DateTime Function() _now;
  final String Function() _newId;

  static const alreadyActive = 'El cliente ya tiene un alquiler activo.';
  static const unknownProduct =
      'El producto de alquiler no está en el dispositivo. Sincronizá y '
      'reintentá.';
  static const unknownDispenser =
      'No se encontró el envase del dispenser en el catálogo. Sincronizá y '
      'reintentá.';
  static String bidonesOutOfRange(int max) =>
      'Podés dejar de 0 a $max bidones.';
  static const negativeReturn =
      'Los envases que devuelve no pueden ser negativos.';

  /// Throws [ValidationFailure] when [productId] is not a rental product on
  /// the device, [customer] already holds an active rental of it,
  /// [bidones] is outside 0..its included quantity, or the dispenser or the
  /// included product is unknown on the device, or a quantity in
  /// [returns] (containers handed back, by code) is negative.
  Future<void> execute({
    required Customer customer,
    required String productId,
    required bool dispenserDelivered,
    required int bidones,
    String? visitId,
    Map<String, int> returns = const {},
  }) async {
    if (returns.values.any((q) => q < 0)) {
      throw const ValidationFailure(negativeReturn);
    }
    // Each one is taken by the movement it goes on; the rest go alone.
    final returned = {
      for (final entry in returns.entries)
        if (entry.value > 0) entry.key: entry.value,
    };
    int takeReturned(String code) => returned.remove(code) ?? 0;

    final offer = await _rentals.findOffer(productId);
    if (offer == null) throw const ValidationFailure(unknownProduct);
    if (bidones < 0 || bidones > offer.includedQuantity) {
      throw ValidationFailure(bidonesOutOfRange(offer.includedQuantity));
    }
    if (await _rentals.hasActiveRental(customer.id, productId)) {
      throw const ValidationFailure(alreadyActive);
    }
    final dispenser = offer.containerType;
    if (dispenserDelivered && dispenser == null) {
      throw const ValidationFailure(unknownDispenser);
    }
    // The bidones go at the customer's price; prepaid, they charge nothing.
    final included = bidones == 0
        ? null
        : (await _products.watchProductsFor(customer.id).first)
              .where((p) => p.id == offer.includedProductId)
              .firstOrNull;
    if (bidones > 0 && included == null) {
      throw const ValidationFailure(unknownProduct);
    }

    // Whole seconds: the server keeps the start to the second and knows a
    // re-sent start by that exact instant, which the queue keeps.
    final now = _now();
    final at = now.subtract(
      Duration(milliseconds: now.millisecond, microseconds: now.microsecond),
    );
    await _transaction(() async {
      await _rentals.startRental(
        customerId: customer.id,
        productId: productId,
        startedOn: dayString(at),
        nextChargeOn: sameDayNextMonth(at),
        at: at,
        visitId: visitId,
      );
      if (dispenserDelivered) {
        await _inventory.recordContainerMovement(
          ContainerMovement(
            id: _newId(),
            customerId: customer.id,
            containerType: dispenser!,
            deliveredQuantity: 1,
            returnedQuantity: takeReturned(dispenser),
            createdAt: at,
            visitId: visitId,
          ),
        );
      }
      final bidonesMovements = [
        if (included?.containerType case final type?)
          ContainerMovement(
            id: _newId(),
            customerId: customer.id,
            containerType: type,
            deliveredQuantity: bidones,
            returnedQuantity: takeReturned(type),
            createdAt: at,
            visitId: visitId,
          ),
      ];
      for (final MapEntry(key: code, value: quantity) in returned.entries) {
        await _inventory.recordContainerMovement(
          ContainerMovement(
            id: _newId(),
            customerId: customer.id,
            containerType: code,
            deliveredQuantity: 0,
            returnedQuantity: quantity,
            createdAt: at,
            visitId: visitId,
          ),
        );
      }
      if (included == null) return;
      final registerDelivery = _registerDelivery;
      if (registerDelivery != null) {
        await registerDelivery.execute(
          RentalDelivery(
            id: _newId(),
            customerId: customer.id,
            date: at,
            visitId: visitId,
            lines: [
              RentalDeliveryLine(productId: included.id, quantity: bidones),
            ],
          ),
          containerMovements: bidonesMovements,
        );
        return;
      }
      await _registerSale.execute(
        Sale(
          id: _newId(),
          customer: customer,
          items: [
            SaleItem(
              product: included,
              quantity: bidones,
              prepaidQuantity: bidones,
            ),
          ],
          total: 0,
          paymentMethod: PaymentMethod.cash,
          date: at,
          visitId: visitId,
        ),
        containerMovements: bidonesMovements,
      );
    });
  }
}
