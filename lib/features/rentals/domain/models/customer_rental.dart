import 'package:flutter/foundation.dart';

/// One monthly charge of a rental, as the server lists it (S17 c).
@immutable
class RentalCharge {
  const RentalCharge({required this.periodStart, required this.amount});

  /// 'YYYY-MM-DD' of the month it charges.
  final String periodStart;

  /// Whole pesos.
  final int amount;

  @override
  bool operator ==(Object other) =>
      other is RentalCharge &&
      other.periodStart == periodStart &&
      other.amount == amount;

  @override
  int get hashCode => Object.hash(periodStart, amount);

  @override
  String toString() => 'RentalCharge($periodStart, $amount)';
}

/// A customer's monthly rental of a product (the dispenser), charged by the
/// server on [nextChargeOn]. Only active ones are shown.
@immutable
class CustomerRental {
  const CustomerRental({
    required this.id,
    required this.customerId,
    required this.productId,
    required this.productName,
    this.startedOn,
    this.nextChargeOn,
    this.fee,
    this.chargeDay,
    this.lastCharges = const [],
    this.quantity = 1,
    this.unitFee,
    this.active = true,
    this.prepaidPeriods,
    this.paidUntil,
    this.nextDueOn,
  });

  /// Local id.
  final String id;
  final String customerId;

  /// Local id of the rental product.
  final String productId;
  final String productName;

  /// 'YYYY-MM-DD'; null while the admin has not set the charge day.
  final String? startedOn;

  /// 'YYYY-MM-DD' of the next charge; null while the admin has not set the
  /// charge day (the server charges nothing until then).
  final String? nextChargeOn;

  /// Monthly fee in whole pesos of the whole rental (every dispenser);
  /// null when the server did not send it.
  final int? fee;

  /// Dispensers the rental covers (S14), 1..20.
  final int quantity;

  /// Fee of one dispenser in whole pesos; null when unknown.
  final int? unitFee;

  /// Fee of one dispenser: [unitFee], else the whole [fee] split by the
  /// dispensers; null when neither is known.
  int? get feePerDispenser =>
      unitFee ?? (fee == null ? null : fee! ~/ quantity);

  /// Day of the month it is charged; null while undated.
  final int? chargeDay;

  /// The last charges, newest first as the server sends them (max 3).
  final List<RentalCharge> lastCharges;

  /// Whether the subscription is in force (not ended).
  final bool active;

  /// Periods paid ahead the server holds and has not used yet (S6, #7);
  /// null when it did not say.
  final int? prepaidPeriods;

  /// 'YYYY-MM-DD' up to which the server counts it paid (S6, #7); null
  /// without prepaid periods or when it did not say.
  final String? paidUntil;

  /// 'YYYY-MM-DD' of the first charge prepaid periods do not cover (S6,
  /// #7); null when the server did not say.
  final String? nextDueOn;

  /// Active but without a charge day yet.
  bool get hasChargeDate => nextChargeOn != null && nextChargeOn!.length >= 10;

  /// This rental with [unitFee] as the fee of one dispenser and the whole
  /// fee [unitFee] × [quantity]; every other field unchanged.
  CustomerRental withUnitFee(int unitFee) => CustomerRental(
    id: id,
    customerId: customerId,
    productId: productId,
    productName: productName,
    startedOn: startedOn,
    nextChargeOn: nextChargeOn,
    fee: unitFee * quantity,
    chargeDay: chargeDay,
    lastCharges: lastCharges,
    quantity: quantity,
    unitFee: unitFee,
    active: active,
    prepaidPeriods: prepaidPeriods,
    paidUntil: paidUntil,
    nextDueOn: nextDueOn,
  );
}
