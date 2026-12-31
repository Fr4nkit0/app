import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';

/// How a rental prepayment was paid, as the history shows it
/// (field-test-8 S3). The single place that turns a prepayment's method
/// into text, so a method with parts (e.g. cash and transfer) extends it
/// here only: "Efectivo", "Transferencia" or
/// "Mixto (Efectivo $50.000 + Transferencia $36.000)" (S4).
String rentalPrepaymentMethodText(RentalPrepayment prepayment) {
  if (prepayment.method != RentalPrepaymentMethod.mixed) {
    return prepayment.method.label;
  }
  final cash = formatMoney(prepayment.amountIn(RentalPrepaymentMethod.cash));
  final transfer = formatMoney(
    prepayment.amountIn(RentalPrepaymentMethod.transfer),
  );
  return '${prepayment.method.label} '
      '(Efectivo $cash + Transferencia $transfer)';
}

/// "1 cuota" or "N cuotas".
String rentalPrepaymentPeriodsText(int periods) =>
    periods == 1 ? '1 cuota' : '$periods cuotas';

/// The detail of a prepayment in the profile Historial and the visit
/// Registro, e.g. "2 cuotas · Efectivo · Alquiler del dispenser".
String rentalPrepaymentDetail(RentalPrepayment prepayment) => [
  rentalPrepaymentPeriodsText(prepayment.periods),
  rentalPrepaymentMethodText(prepayment),
  rentalPrepaymentRentalReference,
].join(' · ');

/// The rental a prepayment belongs to, as the driver names it.
const rentalPrepaymentRentalReference = 'Alquiler del dispenser';

/// The title of a prepayment in the profile Historial and the visit
/// Registro.
const rentalPrepaymentTitle = 'Adelanto de alquiler';
