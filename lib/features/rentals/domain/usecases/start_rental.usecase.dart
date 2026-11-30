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
/// sent. Paid now, it is a normal debt payment linked to the visit, in the
/// same unit of work; left as debt, nothing else is recorded.
///
/// With [carryDispenser] (rental deliveries on), the dispenser delivery
/// travels with the start itself (`dispenser_delivered`, S13): it is
/// recorded linked to the rental and never queued on its own.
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
  static String bidonesOutOfRange(int max) =>
      'Podés dejar de 0 a $max bidones.';
  static const negativeReturn =
      'Los envases que devuelve no pueden ser negativos.';
  static const feeUnresolved =
      'No se pudo calcular la cuota. Dejala como deuda: la carga el sistema.';
  static String feePaymentMismatch(int fee) =>
      'El pago tiene que ser la cuota completa: ${formatMoney(fee)}.';

  /// The first fee of the rental [productId] for [customerId] today: the
  /// agreement in force, else the list price, as the server resolves it
  /// (S9). Null when it cannot be resolved (unknown product, no price).
  Future<int?> firstFee(String customerId, String productId) async {
    final price = await _products.priceFor(customerId, productId, day: _now());
    return price == null || price <= 0 ? null : price;
  }

  /// The dispenser is mandatory (S12 a): [dispenserDelivered] has to be
  /// true, delivering exactly 1, unless the customer already holds one or
  /// more of the rental's container type in custody before the start; then
  /// it has to be false and none is delivered again.
  ///
  /// Throws [ValidationFailure] when [productId] is not a rental product on
  /// the device, [customer] already holds an active rental of it, the
  /// dispenser rule above is broken,
  /// [bidones] is outside 0..its included quantity, or the dispenser or the
  /// included product is unknown on the device, or a quantity in
  /// [returns] (containers handed back, by code) is negative, or
  /// [feePayment] (the first fee paid now; null leaves it as debt) is not
  /// exactly the whole first fee or there is no fee to pay.
  Future<RentalStartResult> execute({
    required Customer customer,
    required String productId,
    required bool dispenserDelivered,
    required int bidones,
    String? visitId,
    Map<String, int> returns = const {},
    PaymentSplit? feePayment,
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
    final fee = await firstFee(customer.id, productId);
    if (feePayment != null) {
      if (fee == null) throw const ValidationFailure(feeUnresolved);
      if (feePayment.cash < 0 ||
          feePayment.transfer < 0 ||
          feePayment.total != fee) {
        throw ValidationFailure(feePaymentMismatch(fee));
      }
    }
    final dispenser = offer.containerType;
    if (dispenserDelivered && dispenser == null) {
      throw const ValidationFailure(unknownDispenser);
    }
    if (dispenser != null) {
      final held = (await _inventory.watchContainerBalances(customer.id).first)
          .where((b) => b.containerType == dispenser)
          .fold<int>(0, (sum, b) => sum + b.quantity);
      if (held > 0 && dispenserDelivered) {
        throw const ValidationFailure(dispenserAlreadyHeld);
      }
      if (held <= 0 && !dispenserDelivered) {
        throw const ValidationFailure(dispenserRequired);
      }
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
        // Carried by the start, the delivery is only that: a dispenser
        // handed back goes on its own movement.
        final carried = dispenserDelivered && _carryDispenser;
        if (dispenserDelivered) {
          await _inventory.recordContainerMovement(
            ContainerMovement(
              id: _newId(),
              customerId: customer.id,
              containerType: dispenser,
              deliveredQuantity: 1,
              returnedQuantity: carried ? 0 : takeReturned(dispenser),
              createdAt: at,
              visitId: visitId,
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
