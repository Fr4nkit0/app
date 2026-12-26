import 'package:app/features/rentals/domain/models/rental_prepayment.dart';

/// How a rental prepayment was paid, as the history shows it
/// (field-test-8 S3). The single place that turns a prepayment's method
/// into text, so a method with parts (e.g. cash and transfer) extends it
/// here only.
String rentalPrepaymentMethodText(RentalPrepayment prepayment) =>
    prepayment.method.label;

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
