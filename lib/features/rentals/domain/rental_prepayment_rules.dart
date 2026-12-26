import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';

/// The rules of a rental prepayment the server also enforces (S6, #7,
/// contract L11), with the server's driver-facing messages.
abstract final class RentalPrepaymentRules {
  static const minPeriods = 1;
  static const maxPeriods = 12;
  static const minReasonLength = 3;
  static const maxReasonLength = 500;

  static const invalidPeriods = 'Podés adelantar de 1 a 12 cuotas.';
  static const rentalNotChargeable =
      'El alquiler no está activo o no tiene día de cobro.';
  static const consumed =
      'No se puede anular: ya se usó al menos una cuota adelantada.';
  static const unknownFee =
      'No se conoce la cuota del alquiler. Sincronizá y reintentá.';
  static const alreadyCancelled = 'Este adelanto ya está anulado.';
  static const disabled =
      'Los adelantos de alquiler todavía no están habilitados.';
  static const reasonTooShort =
      'Escribí el motivo de la anulación (al menos 3 caracteres).';
  static const reasonTooLong = 'El motivo no puede superar los 500 caracteres.';

  /// A mixed prepayment (field test 8, S4) lacks a part above $0.
  static const mixedPartsRequired =
      'Ingresá el efectivo y la transferencia (los dos mayores a \$0).';

  /// A mixed prepayment's parts do not add up to its total, as the server
  /// says it.
  static const mixedMismatch =
      'El efectivo y la transferencia no suman el total del adelanto.';

  /// "El monto no coincide con 3 cuotas de $43.000.", as the server says
  /// it.
  static String amountMismatch(int periods, int periodFee) =>
      'El monto no coincide con $periods cuotas de ${formatMoney(periodFee)}.';

  /// The fee one period is locked at (D3): the rental's whole current fee,
  /// else one dispenser's fee × the dispensers; null when neither is known.
  static int? periodFeeOf(CustomerRental rental) =>
      rental.fee ??
      (rental.unitFee == null ? null : rental.unitFee! * rental.quantity);

  /// What [periods] at [periodFee] cost.
  static int amountFor(int periods, int periodFee) => periods * periodFee;

  /// Throws [ValidationFailure] outside 1..12 (D7).
  static void validatePeriods(int periods) {
    if (periods < minPeriods || periods > maxPeriods) {
      throw const ValidationFailure(invalidPeriods);
    }
  }

  /// Throws [ValidationFailure] unless [rental] is on the device, active and
  /// has a charge day.
  static CustomerRental ensureChargeable(CustomerRental? rental) {
    if (rental == null || !rental.active || !rental.hasChargeDate) {
      throw const ValidationFailure(rentalNotChargeable);
    }
    return rental;
  }

  /// Throws [ValidationFailure] unless [amount] is [periods] × [periodFee].
  static void validateAmount({
    required int amount,
    required int periods,
    required int periodFee,
  }) {
    if (amount != amountFor(periods, periodFee)) {
      throw ValidationFailure(amountMismatch(periods, periodFee));
    }
  }

  /// Throws [ValidationFailure] unless both parts of a mixed prepayment
  /// are above 0 ([mixedPartsRequired]).
  static void validateMixedParts({
    required int? cashAmount,
    required int? transferAmount,
  }) {
    if (cashAmount == null ||
        transferAmount == null ||
        cashAmount <= 0 ||
        transferAmount <= 0) {
      throw const ValidationFailure(mixedPartsRequired);
    }
  }

  /// Throws [ValidationFailure] unless [cashAmount] + [transferAmount] is
  /// [amount] ([mixedMismatch]).
  static void validateMixedSum({
    required int cashAmount,
    required int transferAmount,
    required int amount,
  }) {
    if (cashAmount + transferAmount != amount) {
      throw const ValidationFailure(mixedMismatch);
    }
  }

  /// Throws [ValidationFailure] unless [prepayment] is active with no period
  /// used (D9).
  static void ensureCancellable(RentalPrepayment prepayment) {
    if (prepayment.status == RentalPrepaymentStatus.cancelled) {
      throw const ValidationFailure(alreadyCancelled);
    }
    if (prepayment.consumedPeriods > 0) {
      throw const ValidationFailure(consumed);
    }
  }

  /// The trimmed cancellation reason; throws [ValidationFailure] outside
  /// 3..500 characters.
  static String validateReason(String reason) {
    final trimmed = reason.trim();
    if (trimmed.length < minReasonLength) {
      throw const ValidationFailure(reasonTooShort);
    }
    if (trimmed.length > maxReasonLength) {
      throw const ValidationFailure(reasonTooLong);
    }
    return trimmed;
  }
}
