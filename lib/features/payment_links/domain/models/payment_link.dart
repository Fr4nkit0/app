import 'package:flutter/foundation.dart';

/// What a payment link charges (S5).
enum PaymentLinkPurpose {
  /// What is left to pay of one sale.
  sale('SALE'),

  /// The customer's debt, or a part of it.
  balance('BALANCE'),

  /// Any amount, which may leave credit in the customer's favor.
  free('FREE');

  const PaymentLinkPurpose(this.wire);

  final String wire;
}

/// Where a payment link stands on the server (S5).
enum PaymentLinkStatus {
  pending,
  paid,
  expired,
  cancelled;

  /// The status the server calls [wire]; one the app does not know yet
  /// keeps the link waiting.
  static PaymentLinkStatus fromWire(Object? wire) => switch (wire) {
    'PAID' => paid,
    'EXPIRED' => expired,
    'CANCELLED' => cancelled,
    _ => pending,
  };
}

/// The transfer Mercado Pago confirmed for a paid link, as the server
/// recorded it (S1, S5).
@immutable
class PaidLinkPayment {
  const PaidLinkPayment({
    required this.serverId,
    required this.amount,
    required this.paidAt,
    this.transferDate,
    this.needsReview = false,
    this.customerBalance,
  });

  final int serverId;

  /// Whole pesos; what Mercado Pago reports, which may differ from the
  /// link's amount (L6).
  final int amount;

  final DateTime paidAt;

  /// The day Mercado Pago approved it.
  final DateTime? transferDate;

  /// The office has to look at it: another amount, or a link that was no
  /// longer valid (L6).
  final bool needsReview;

  /// The customer's balance on the server once this payment counted, in
  /// whole pesos; null when the server does not say.
  final int? customerBalance;
}

/// A Mercado Pago checkout link the server created for a customer (S5).
@immutable
class PaymentLink {
  const PaymentLink({
    required this.uuid,
    required this.initPoint,
    required this.amount,
    required this.status,
    this.expiresAt,
    this.payment,
  });

  final String uuid;

  /// The checkout URL; the QR shows it (S6).
  final String initPoint;

  /// Whole pesos, fixed when the link was created.
  final int amount;

  final PaymentLinkStatus status;
  final DateTime? expiresAt;

  /// Set once the link is [PaymentLinkStatus.paid].
  final PaidLinkPayment? payment;
}
