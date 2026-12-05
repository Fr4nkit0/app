import 'package:flutter/foundation.dart';

/// The cash of the driver's day (S2, #16): what they collected in cash and
/// what they spent, both in whole pesos.
@immutable
class DayCash {
  const DayCash({required this.collected, required this.expenses});

  /// Today's cash payments that are not cancelled.
  final int collected;

  /// Today's driver expenses that are not cancelled.
  final int expenses;

  /// The cash the driver hands in: [collected] minus [expenses]. Negative
  /// when they spent more than they collected.
  int get toHandIn => collected - expenses;

  @override
  bool operator ==(Object other) =>
      other is DayCash &&
      other.collected == collected &&
      other.expenses == expenses;

  @override
  int get hashCode => Object.hash(collected, expenses);

  @override
  String toString() => 'DayCash(collected: $collected, expenses: $expenses)';
}
