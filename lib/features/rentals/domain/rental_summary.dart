import 'package:app/core/utils/money_formatter.dart';

/// "3 bidones a favor", "1 bidón a favor", "Debe 2 bidones"; null at 0.
String? bidonesPhrase(int units) {
  if (units == 0) return null;
  final count = units.abs();
  final noun = count == 1 ? 'bidón' : 'bidones';
  return units > 0 ? '$count $noun a favor' : 'Debe $count $noun';
}

/// The one-line rental summary of a customer with an active rental on the
/// route stop cards and the visit (S16 a): "Alquiler · 3 bidones a favor ·
/// debe $43.000". [units] are the customer's units in favor (below zero
/// when they took more than they had) and [debt] the account balance, shown
/// only above zero; every zero part is left out ("Alquiler").
String rentalSummaryText({required int units, required int debt}) => [
  'Alquiler',
  ?bidonesPhrase(units),
  if (debt > 0) 'debe ${formatMoney(debt)}',
].join(' · ');
