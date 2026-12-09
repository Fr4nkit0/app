import 'package:flutter/foundation.dart';

/// The cash of the driver's day (S2, #16; S6, #7): what they collected in
/// cash, the rentals paid ahead in cash and what they spent, all in whole
/// pesos.
@immutable
class DayCash {
  const DayCash({
    required this.collected,
    this.expenses = 0,
    this.rentalPrepayments,
    this.showsExpenses = true,
  });

  /// Today's cash payments that are not cancelled.
  final int collected;

  /// Today's driver expenses that are not cancelled; 0 with the driver
  /// expenses flag off.
  final int expenses;

  /// Today's cash rental prepayments that are not cancelled ("Alquileres
  /// adelantados", D8); null with the rental prepayments flag off, which
  /// leaves them out.
  final int? rentalPrepayments;

  /// Whether the "Gastos" line shows: the driver expenses flag.
  final bool showsExpenses;

  /// The cash the driver hands in: [collected] plus [rentalPrepayments]
  /// minus [expenses]. Negative when they spent more than they took in.
  int get toHandIn => collected + (rentalPrepayments ?? 0) - expenses;

  @override
  bool operator ==(Object other) =>
      other is DayCash &&
      other.collected == collected &&
      other.expenses == expenses &&
      other.rentalPrepayments == rentalPrepayments &&
      other.showsExpenses == showsExpenses;

  @override
  int get hashCode =>
      Object.hash(collected, expenses, rentalPrepayments, showsExpenses);

  @override
  String toString() =>
      'DayCash(collected: $collected, expenses: $expenses, '
      'rentalPrepayments: $rentalPrepayments)';
}
