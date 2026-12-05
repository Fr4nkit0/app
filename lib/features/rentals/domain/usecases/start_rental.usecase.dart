import 'package:uuid/uuid.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/payments/domain/usecases/register_debt_payment.usecase.dart';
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

/// What a rental start left: the bidones handed over now and the units of
/// the included product the customer holds in favor after it (the ones
/// they already had count too).
typedef RentalStartResult = ({int bidonesLeft, int unitsInFavor});

/// The driver starts a customer's rental from the app (S17 a), in one unit
/// of work: the active rental (started today, first charge the same day next
/// month) with its start queued for the server, the included units credited
/// in favor, the dispenser as a normal DELIVERED container movement, and
/// the bidones left now as a normal sale whose lines are all prepaid (it
/// charges nothing and consumes the units just credited).
///
/// The first fee (S6 b, S9) is the customer's price for the rental product
/// today ([firstFee]): the server charges it when it accepts the start, and
/// the device charges it to the account at once, kept until the start is
/// sent. Paid now, whole or in part (S4), the amount paid is a normal debt
/// payment linked to the visit, in the same unit of work, and the rest
/// stays owed; left as debt, nothing else is recorded.
///
/// With [carryDispenser] (rental deliveries on), the dispenser delivery
/// travels with the start itself (`dispensers_delivered`, S13, S15): it is
/// recorded linked to the rental and never queued on its own. Only then
/// can one rental cover more than one dispenser (S14): the fee is the
/// customer's price × the quantity, the included units are credited × the
/// quantity, and the start delivers the dispensers the customer lacks.
///
/// With rental deliveries on ([registerDelivery] set), those bidones are a
/// rental delivery instead of a $0 sale (S1): they travel as their own
/// `rental_deliveries` record, not with the start.
///
/// The containers the customer hands back at the start (S6 a) go as the
/// returned quantity of the start's movement of the same type, or as a
/// movement of their own with nothing delivered, linked to the same visit.
/// When the start makes a rental delivery, the bidones and those returns
/// are linked to it (S10), so cancelling it undoes them; the dispenser
/// (and a dispenser handed back on its movement) is not: it belongs to the
/// rental, which stays active. With no delivery they all stay unlinked,
/// with the visit.
///
/// The dispenser movements carry today's route (field test 5, S17), so the
/// truck count takes them in also when the start is made from the profile
/// without a visit; the route stays on the device, the push never sends it.
class StartRentalUseCase {
  StartRentalUseCase(
    this._rentals, {
    required InventoryRepository inventory,
    required ProductRepository products,
    required RegisterSaleUseCase registerSale,
    required RegisterDebtPaymentUseCase registerPayment,
    RegisterRentalDeliveryUseCase? registerDelivery,
    bool carryDispenser = false,
    required TransactionRunner transaction,
    DateTime Function()? now,
    String Function() newId = _uuidV4,
  }) : _inventory = inventory,
       _products = products,
       _registerSale = registerSale,
       _registerPayment = registerPayment,
       _registerDelivery = registerDelivery,
       _carryDispenser = carryDispenser,
       _transaction = transaction,
       _now = now ?? DateTime.now,
       _newId = newId;

  final RentalRepository _rentals;
  final InventoryRepository _inventory;
  final ProductRepository _products;
  final RegisterSaleUseCase _registerSale;
  final RegisterDebtPaymentUseCase _registerPayment;
  final RegisterRentalDeliveryUseCase? _registerDelivery;

  /// Whether the delivered dispenser travels with the start
  /// (`dispenser_delivered`, S13) instead of as its own movement.
  final bool _carryDispenser;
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
  static const dispenserRequired =
      'El alta entrega el dispenser: el cliente no tiene uno en comodato.';
  static const dispenserAlreadyHeld =
      'El cliente ya tiene el dispenser en comodato: no se entrega otro.';
  static String dispensersAlreadyHeld(int quantity) =>
      'El cliente ya tiene los $quantity dispensers en comodato: no se '
      'entregan más.';
  static String dispensersToDeliver(int count, {required int held}) =>
      'El alta entrega ${dispensersPhrase(count)}: el cliente ya tiene '
      '$held en comodato.';
  static const quantityOutOfRange =
      'La cantidad de dispensers va de 1 a $maxQuantity.';
  static const quantityNeedsServer =
      'Por ahora el alquiler cubre un solo dispenser.';

  /// The most dispensers one rental covers (S15).
  static const maxQuantity = 20;

  /// "1 dispenser", "3 dispensers".
  static String dispensersPhrase(int n) =>
      n == 1 ? '1 dispenser' : '$n dispensers';

  /// The dispensers a start of [quantity] delivers when the customer holds
  /// [held] of the rental's type: the ones they lack, never fewer than 0.
  static int dispensersToDeliverFor(int quantity, int held) =>
      held >= quantity ? 0 : quantity - (held < 0 ? 0 : held);
  static String bidonesOutOfRange(int max) =>
      'Podés dejar de 0 a $max bidones.';
  static const negativeReturn =
      'Los envases que devuelve no pueden ser negativos.';
  static const feeUnresolved =
      'No se pudo calcular la cuota. Dejala como deuda: la carga el sistema.';
  static String feePaymentOutOfRange(int fee) =>
      'El pago de la cuota tiene que ser mayor a \$0 y hasta '
      '${formatMoney(fee)}.';

  /// The fee of one dispenser of the rental [productId] for [customerId]
  /// today: the agreement in force, else the list price, as the server
  /// resolves it (S9); the first fee is this × the quantity (S15). Null
  /// when it cannot be resolved (unknown product, no price).
  Future<int?> firstFee(String customerId, String productId) async {
    final price = await _products.priceFor(customerId, productId, day: _now());
    return price == null || price <= 0 ? null : price;
  }

  /// The dispensers are mandatory (S12 a, S14): [dispensersDelivered] has
  /// to be exactly the ones the customer lacks of [quantity]
  /// ([dispensersToDeliverFor] with the custody of the rental's container
  /// type before the start), so a start delivers fewer only when the
  /// customer already holds them, and none when they hold them all.
  ///
  /// Throws [ValidationFailure] when [productId] is not a rental product on
  /// the device, [customer] already holds an active rental of it,
  /// [quantity] is outside 1..[maxQuantity] (only 1 without
  /// [carryDispenser]), the dispenser rule above is broken,
  /// [bidones] is outside 0..its included quantity × [quantity], or the
  /// dispenser or the
  /// included product is unknown on the device, or a quantity in
  /// [returns] (containers handed back, by code) is negative, or
  /// [feePayment] (the first fee paid now, whole or in part; null leaves it
  /// as debt) has a negative part, is 0 or exceeds the first fee, or there
  /// is no fee to pay.
  Future<RentalStartResult> execute({
    required Customer customer,
    required String productId,
    int quantity = 1,
    required int dispensersDelivered,
    required int bidones,
    String? visitId,
    Map<String, int> returns = const {},
    PaymentSplit? feePayment,
  }) async {
    if (quantity < 1 || quantity > maxQuantity) {
      throw const ValidationFailure(quantityOutOfRange);
    }
    // Only the server deploy that carries the dispensers knows a quantity.
    if (quantity > 1 && !_carryDispenser) {
      throw const ValidationFailure(quantityNeedsServer);
    }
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
    final includedBidones = offer.includedQuantity * quantity;
    if (bidones < 0 || bidones > includedBidones) {
      throw ValidationFailure(bidonesOutOfRange(includedBidones));
    }
    if (await _rentals.hasActiveRental(customer.id, productId)) {
      throw const ValidationFailure(alreadyActive);
    }
    final unitFee = await firstFee(customer.id, productId);
    final fee = unitFee == null ? null : unitFee * quantity;
    if (feePayment != null) {
      if (fee == null) throw const ValidationFailure(feeUnresolved);
      if (feePayment.cash < 0 ||
          feePayment.transfer < 0 ||
          feePayment.total <= 0 ||
          feePayment.total > fee) {
        throw ValidationFailure(feePaymentOutOfRange(fee));
      }
    }
    final dispenser = offer.containerType;
    if (dispensersDelivered > 0 && dispenser == null) {
      throw const ValidationFailure(unknownDispenser);
    }
    if (dispenser != null) {
      final held = (await _inventory.watchContainerBalances(customer.id).first)
          .where((b) => b.containerType == dispenser)
          .fold<int>(0, (sum, b) => sum + b.quantity);
      final toDeliver = dispensersToDeliverFor(quantity, held);
      if (dispensersDelivered != toDeliver) {
        throw ValidationFailure(switch ((quantity, toDeliver)) {
          (1, 0) => dispenserAlreadyHeld,
          (1, _) => dispenserRequired,
          (_, 0) => dispensersAlreadyHeld(quantity),
          _ => dispensersToDeliver(toDeliver, held: held < 0 ? 0 : held),
        });
      }
    } else if (dispensersDelivered < 0) {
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
      final rentalId = await _rentals.startRental(
        customerId: customer.id,
        productId: productId,
        startedOn: dayString(at),
        nextChargeOn: sameDayNextMonth(at),
        at: at,
        visitId: visitId,
        firstFee: fee,
        quantity: quantity,
        unitFee: unitFee,
      );
      // After the start, as the server takes them: the charge, then the
      // payment that settles it.
      if (feePayment != null) {
        await _registerPayment.execute(
          customerId: customer.id,
          split: feePayment,
          visitId: visitId,
        );
      }
      if (dispenser != null) {
        // The truck the dispensers leave from or come back to (S17).
        final routeId = await _inventory.todayRouteId(at);
        // Carried by the start, the delivery is only that: a dispenser
        // handed back goes on its own movement.
        final carried = dispensersDelivered > 0 && _carryDispenser;
        if (dispensersDelivered > 0) {
          await _inventory.recordContainerMovement(
            ContainerMovement(
              id: _newId(),
              customerId: customer.id,
              containerType: dispenser,
              deliveredQuantity: dispensersDelivered,
              returnedQuantity: carried ? 0 : takeReturned(dispenser),
              createdAt: at,
              visitId: visitId,
              routeId: routeId,
              rentalStartId: carried ? rentalId : null,
            ),
          );
        }
        // A returned dispenser goes alone either way: like the delivered
        // one, it never travels with the rental delivery, so cancelling the
        // delivery does not undo it.
        final returnedDispensers = takeReturned(dispenser);
        if (returnedDispensers > 0) {
          await _inventory.recordContainerMovement(
            ContainerMovement(
              id: _newId(),
              customerId: customer.id,
              containerType: dispenser,
              deliveredQuantity: 0,
              returnedQuantity: returnedDispensers,
              createdAt: at,
              visitId: visitId,
              routeId: routeId,
            ),
          );
        }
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
      final returnMovements = [
        for (final MapEntry(key: code, value: quantity) in returned.entries)
          ContainerMovement(
            id: _newId(),
            customerId: customer.id,
            containerType: code,
            deliveredQuantity: 0,
            returnedQuantity: quantity,
            createdAt: at,
            visitId: visitId,
          ),
      ];
      final registerDelivery = _registerDelivery;
      if (included != null && registerDelivery != null) {
        // One reference for the start (S10): the bidones and every return
        // travel with the rental delivery, so cancelling it undoes them.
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
          containerMovements: [...bidonesMovements, ...returnMovements],
        );
        return;
      }
      for (final movement in returnMovements) {
        await _inventory.recordContainerMovement(movement);
      }
      if (included == null) return;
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
    final units = await _rentals.watchUnitsInFavor(customer.id).first;
    return (
      bidonesLeft: bidones,
      unitsInFavor:
          units
              .where((u) => u.productId == offer.includedProductId)
              .firstOrNull
              ?.units ??
          0,
    );
  }
}
