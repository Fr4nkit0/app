import 'package:flutter/foundation.dart';

/// What a driver expense was for, with its wire code and its driver-facing
/// label (S2, #16).
enum ExpenseCategory {
  cng('CNG', 'GNC'),
  oil('OIL', 'Aceite'),
  food('FOOD', 'Comida'),
  other('OTHER', 'Otro');

  const ExpenseCategory(this.wireName, this.label);

  final String wireName;
  final String label;

  /// The category of [value]; any code the app does not know reads as
  /// [other], so a newer server category is still listed and counted.
  static ExpenseCategory fromWire(String? value) =>
      values.where((c) => c.wireName == value).firstOrNull ?? other;
}

/// Where an expense stands on the device.
enum DriverExpenseStatus {
  /// Recorded on the device and not pushed yet: it can still be edited or
  /// deleted.
  pending,

  /// The server holds it: it can only be cancelled.
  confirmed,

  /// Cancelled, on the device or by the office; it no longer counts.
  cancelled,
}

/// Who recorded an expense.
enum ExpenseOrigin {
  /// The driver, on this device.
  driver('driver'),

  /// The office, from the web; read-only on the phone.
  office('office');

  const ExpenseOrigin(this.wireName);

  final String wireName;

  /// The server sends "DRIVER" | "OFFICE"; case is ignored and an absent
  /// origin is the driver's.
  static ExpenseOrigin fromWire(Object? value) =>
      value is String && value.toLowerCase() == office.wireName
      ? office
      : driver;
}

/// Money the driver spent during the day (CNG, oil, food, other), taken out
/// of the cash they hand in.
@immutable
class DriverExpense {
  const DriverExpense({
    required this.id,
    required this.category,
    required this.amount,
    required this.spentAt,
    required this.origin,
    required this.status,
    this.note,
    this.cancelledAt,
    this.cancellationReason,
  });

  /// Client uuid: the server's idempotency key.
  final String id;
  final ExpenseCategory category;

  /// Whole pesos, 1..1.000.000.
  final int amount;
  final String? note;
  final DateTime spentAt;
  final ExpenseOrigin origin;
  final DriverExpenseStatus status;
  final DateTime? cancelledAt;
  final String? cancellationReason;

  /// Whether it still counts against the cash to hand in.
  bool get counts => status != DriverExpenseStatus.cancelled;

  /// Edited or deleted only before the push, and only the driver's own.
  bool get canEdit =>
      origin == ExpenseOrigin.driver && status == DriverExpenseStatus.pending;

  /// Cancelled only after the push, and only the driver's own.
  bool get canCancel =>
      origin == ExpenseOrigin.driver && status == DriverExpenseStatus.confirmed;

  DriverExpense copyWith({
    ExpenseCategory? category,
    int? amount,
    String? Function()? note,
  }) => DriverExpense(
    id: id,
    category: category ?? this.category,
    amount: amount ?? this.amount,
    note: note == null ? this.note : note(),
    spentAt: spentAt,
    origin: origin,
    status: status,
    cancelledAt: cancelledAt,
    cancellationReason: cancellationReason,
  );

  @override
  bool operator ==(Object other) =>
      other is DriverExpense &&
      other.id == id &&
      other.category == category &&
      other.amount == amount &&
      other.note == note &&
      other.spentAt == spentAt &&
      other.origin == origin &&
      other.status == status &&
      other.cancelledAt == cancelledAt &&
      other.cancellationReason == cancellationReason;

  @override
  int get hashCode => Object.hash(
    id,
    category,
    amount,
    note,
    spentAt,
    origin,
    status,
    cancelledAt,
    cancellationReason,
  );
}

/// What the [expenses] that still count add up to.
int countedExpensesTotal(Iterable<DriverExpense> expenses) =>
    expenses.where((e) => e.counts).fold(0, (sum, e) => sum + e.amount);
