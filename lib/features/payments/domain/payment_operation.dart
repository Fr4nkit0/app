import 'package:flutter/foundation.dart';

import 'package:app/features/payments/domain/models/payment.dart';

/// What a payment of an operation paid (field-test-8 S7).
enum PaymentConceptKind {
  /// It settled a sale.
  sale('Venta'),

  /// It paid previous debt, linked to no sale.
  previousDebt('Deuda anterior');

  const PaymentConceptKind(this.label);

  /// How the concept reads inside the cobro card.
  final String label;
}

/// One payment of an operation as its card lists it: what it paid, by which
/// method and how much.
@immutable
class PaymentConcept {
  const PaymentConcept(this.payment);

  final Payment payment;

  PaymentConceptKind get kind => payment.saleId == null
      ? PaymentConceptKind.previousDebt
      : PaymentConceptKind.sale;

  String get label => kind.label;
  PaymentType get type => payment.type;
  int get amount => payment.amount;
  bool get isCancelled => payment.isCancelled;
}

/// The payments one collection created (field-test-8 S7): a sale's payments
/// with the debt paid with them, or the parts of a mixed debt payment; a
/// payment without an operation id is an operation of its own.
@immutable
class PaymentOperation {
  const PaymentOperation({required this.id, required this.payments});

  /// The operation id its payments share, or the id of its only payment.
  final String id;

  /// Oldest first; never empty.
  final List<Payment> payments;

  /// Whether it holds more than one payment, so it shows as one card with
  /// its concepts instead of the payment's own row.
  bool get isGrouped => payments.length > 1;

  DateTime get createdAt => payments.first.createdAt;

  /// One concept per payment, oldest first.
  List<PaymentConcept> get concepts => [
    for (final payment in payments) PaymentConcept(payment),
  ];

  /// Whether every payment of it was cancelled.
  bool get isCancelled => payments.every((p) => p.isCancelled);

  /// What it still counts for: the payments not cancelled; the whole amount
  /// when every one was cancelled, shown struck through.
  int get total {
    final counting = isCancelled
        ? payments
        : payments.where((p) => !p.isCancelled);
    return counting.fold(0, (sum, p) => sum + p.amount);
  }

  /// Its payments that "Anular cobro" can cancel on [now]'s day: those that
  /// did not settle a sale, of that day, that still count
  /// ([Payment.isCancellableOn]). A sale's parts go with the sale.
  List<Payment> cancellablePaymentsOn(DateTime now) => [
    for (final payment in payments)
      if (payment.isCancellableOn(now)) payment,
  ];
}

/// [payments] (of one visit or customer) grouped by operation
/// ([Payment.operationId], or the payment's own id when it has none), each
/// with its payments oldest first, the operations ordered by their first
/// payment. Ties keep the given order.
List<PaymentOperation> groupPaymentOperations(Iterable<Payment> payments) {
  final ordered = payments.indexed.toList()
    ..sort((a, b) {
      final byDate = a.$2.createdAt.compareTo(b.$2.createdAt);
      return byDate != 0 ? byDate : a.$1.compareTo(b.$1);
    });
  final groups = <String, List<Payment>>{};
  for (final (_, payment) in ordered) {
    groups
        .putIfAbsent(payment.operationId ?? payment.id, () => [])
        .add(payment);
  }
  return [
    for (final MapEntry(key: id, value: grouped) in groups.entries)
      PaymentOperation(id: id, payments: List.unmodifiable(grouped)),
  ];
}
