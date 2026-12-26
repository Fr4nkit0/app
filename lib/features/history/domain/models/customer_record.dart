import 'package:flutter/foundation.dart';

import 'package:app/features/balance_corrections/domain/models/balance_correction.dart';
import 'package:app/features/history/domain/models/reschedule_target.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/same_day.dart';

enum CustomerRecordType {
  visit,
  sale,
  payment,
  containerMovement,

  /// Units delivered fully paid with units in favor, with no sale (S1).
  rentalDelivery,

  /// A balance the driver or the office counted and corrected: the debt,
  /// the custody of a container type or the units in favor of a product.
  balanceCorrection,

  /// Whole periods of a rental the customer paid ahead (field-test-8 S3).
  rentalPrepayment,
}

/// A product line of a sale or a rental delivery, e.g. 8 × Agua 20L.
@immutable
class CustomerRecordItem {
  const CustomerRecordItem({required this.productName, required this.quantity});

  final String productName;
  final int quantity;
}

/// One record of a customer stored on the device, whoever made it: a visit,
/// a sale, a payment, a container movement, a rental delivery or a balance
/// correction, from this device, from the server's sync or from the
/// customer's downloaded history (S3).
@immutable
class CustomerRecord {
  const CustomerRecord({
    required this.id,
    required this.type,
    required this.date,
    this.amount,
    this.isCancelled = false,
    this.isRejected = false,
    this.cancelledByAdmin = false,
    this.visitId,
    this.stopId,
    this.saleId,
    this.outcomeName,
    this.outcomeCode,
    this.outcomeTriggersReschedule = false,
    this.rescheduledTo,
    this.observations,
    this.saleMethod,
    this.saleItems = const [],
    this.paymentType,
    this.transferDate,
    this.operationId,
    this.containerType,
    this.deliveredQuantity = 0,
    this.returnedQuantity = 0,
    this.isDownloaded = false,
    this.correctionTarget,
    this.productName,
    this.seenBalance,
    this.countedBalance,
    this.rentalPrepayment,
  });

  /// Local id of the record in its own table; for a downloaded record, an
  /// id built from its kind and server id.
  final String id;
  final CustomerRecordType type;
  final DateTime date;

  /// Total of a sale or amount of a payment; null for a rental delivery.
  final int? amount;

  /// A cancelled sale, payment or rental delivery, or a movement of a
  /// cancelled sale or rental delivery.
  final bool isCancelled;

  /// A rental delivery the server refused: its units were already given
  /// back, so it cannot be cancelled.
  final bool isRejected;

  /// A sale or payment the office cancelled, not the driver.
  final bool cancelledByAdmin;

  /// The visit (its stop's id) a sale, payment, rental delivery or
  /// container movement was made in; null for an off-route one, made from
  /// the customer profile.
  final String? visitId;

  /// The route stop a visit was recorded at; null for other records.
  final String? stopId;

  /// The sale a payment settled or a container movement delivered with.
  final String? saleId;

  /// Visit outcome as the catalog names it.
  final String? outcomeName;

  /// Server code of the visit outcome (e.g. "absent"), for its icon.
  final String? outcomeCode;

  /// Whether the visit outcome rescheduled the stop.
  final bool outcomeTriggersReschedule;

  /// Where a rescheduled visit was moved to, when the device knows it
  /// (field-test-7 S2); null for other records or an unknown target.
  final RescheduleTarget? rescheduledTo;
  final String? observations;

  final PaymentMethod? saleMethod;

  /// The product lines of a sale or a rental delivery.
  final List<CustomerRecordItem> saleItems;

  final PaymentType? paymentType;

  /// The day a transfer payment was made or notified (S1, #15); null for
  /// any other record or when not recorded.
  final DateTime? transferDate;

  /// The collection a payment is part of (field-test-8 S7), shared with the
  /// other payments of the same charge; null for any other record, a
  /// payment of its own or one downloaded from the server.
  final String? operationId;

  /// Catalog code of the moved container.
  final String? containerType;
  final int deliveredQuantity;
  final int returnedQuantity;

  /// A record of the customer's server history downloaded for reading
  /// only (S3): it may be another driver's or the office's, so the device
  /// never cancels it.
  final bool isDownloaded;

  /// What a balance correction corrected; null for other records.
  final BalanceTarget? correctionTarget;

  /// The product whose units in favor a balance correction corrected.
  final String? productName;

  /// The balance a correction saw and the one it counted: whole pesos for
  /// the debt, a count for containers and units.
  final int? seenBalance;
  final int? countedBalance;

  /// The prepayment a rental prepayment record is (field-test-8 S3), with
  /// its periods and method; null for other records.
  final RentalPrepayment? rentalPrepayment;

  /// A payment record as a [Payment], to group it by operation
  /// (field-test-8 S7) and read its method like a payment's.
  Payment asPayment() => Payment(
    id: id,
    customerId: '',
    amount: amount ?? 0,
    type: paymentType ?? PaymentType.cash,
    createdAt: date,
    visitId: visitId,
    saleId: saleId,
    isCancelled: isCancelled,
    transferDate: transferDate,
    operationId: operationId,
  );

  /// An off-route sale or rental delivery, or an off-route payment that did
  /// not settle a sale, of [now]'s day that still counts: the driver can
  /// cancel it from the profile. A visit's records are cancelled from the
  /// visit. A rental delivery the server refused is not, nor a downloaded
  /// record.
  bool isCancellableOn(DateTime now) =>
      !isDownloaded &&
      !isCancelled &&
      !isRejected &&
      visitId == null &&
      switch (type) {
        CustomerRecordType.sale || CustomerRecordType.rentalDelivery => true,
        CustomerRecordType.payment => saleId == null,
        CustomerRecordType.visit ||
        CustomerRecordType.containerMovement ||
        CustomerRecordType.balanceCorrection ||
        // Cancelled from the rental's prepayments, not from the history.
        CustomerRecordType.rentalPrepayment => false,
      } &&
      isSameDay(date, now);
}
