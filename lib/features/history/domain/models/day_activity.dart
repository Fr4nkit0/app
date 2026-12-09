import 'package:flutter/foundation.dart';

/// The sales of the driver's day that are not cancelled (S8), in whole
/// pesos: shown under the Ventas filter of the history.
@immutable
class DaySales {
  const DaySales({
    this.count = 0,
    this.total = 0,
    this.collected = 0,
    this.owed = 0,
  });

  /// How many sales.
  final int count;

  /// What they were sold for ("Total vendido").
  final int total;

  /// What was paid at the sale, cash plus transfer ("Cobrado en el
  /// momento").
  final int collected;

  /// What was left on the customers' account ("Fiado"). The credit in
  /// favor a sale consumed is neither [collected] nor [owed].
  final int owed;

  @override
  bool operator ==(Object other) =>
      other is DaySales &&
      other.count == count &&
      other.total == total &&
      other.collected == collected &&
      other.owed == owed;

  @override
  int get hashCode => Object.hash(count, total, collected, owed);

  @override
  String toString() =>
      'DaySales(count: $count, total: $total, collected: $collected, '
      'owed: $owed)';
}

/// The visits of the driver's day (S8): shown under the Visitas filter of
/// the history.
@immutable
class DayVisits {
  const DayVisits({this.total = 0, this.withSale = 0});

  /// How many visits.
  final int total;

  /// The visits with at least one sale that is not cancelled.
  final int withSale;

  /// The visits without one.
  int get withoutSale => total - withSale;

  @override
  bool operator ==(Object other) =>
      other is DayVisits && other.total == total && other.withSale == withSale;

  @override
  int get hashCode => Object.hash(total, withSale);

  @override
  String toString() => 'DayVisits(total: $total, withSale: $withSale)';
}

/// The containers of one type delivered and taken back during the driver's
/// day (S8): one row under the Entregas filter of the history.
@immutable
class DayContainerFlow {
  const DayContainerFlow({
    required this.code,
    required this.label,
    this.delivered = 0,
    this.returned = 0,
  });

  /// The container type's catalog code.
  final String code;

  /// The name the driver knows the type by; the [code] without one.
  final String label;

  /// Containers left with the customers ("Entregados").
  final int delivered;

  /// Containers taken back ("Devueltos").
  final int returned;

  DayContainerFlow withLabel(String label) => DayContainerFlow(
    code: code,
    label: label,
    delivered: delivered,
    returned: returned,
  );

  @override
  bool operator ==(Object other) =>
      other is DayContainerFlow &&
      other.code == code &&
      other.label == label &&
      other.delivered == delivered &&
      other.returned == returned;

  @override
  int get hashCode => Object.hash(code, label, delivered, returned);

  @override
  String toString() =>
      'DayContainerFlow($code "$label", delivered: $delivered, '
      'returned: $returned)';
}
