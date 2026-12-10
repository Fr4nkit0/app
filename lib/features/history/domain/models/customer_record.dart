import 'package:flutter/foundation.dart';

import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/same_day.dart';

enum CustomerRecordType {
  visit,
  sale,
  payment,
  containerMovement,

  /// Units delivered fully paid with units in favor, with no sale (S1).
  rentalDelivery,
}

/// A product line of a sale or a rental delivery, e.g. 8 × Agua 20L.
@immutable
class CustomerRecordItem {
  const CustomerRecordItem({required this.productName, required this.quantity});

  final String productName;
  final int quantity;
}

/// One record of a customer stored on the device, whoever made it: a visit,
/// a sale, a payment or a container movement, from this device or from the
/// server.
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
    this.observations,
    this.saleMethod,
    this.saleItems = const [],
    this.paymentType,
    this.transferDate,
    this.containerType,
    this.deliveredQuantity = 0,
    this.returnedQuantity = 0,
  });

  /// Local id of the record in its own table.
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
  final String? observations;

  final PaymentMethod? saleMethod;

  /// The product lines of a sale or a rental delivery.
  final List<CustomerRecordItem> saleItems;

  final PaymentType? paymentType;

  /// The day a transfer payment was made or notified (S1, #15); null for
  /// any other record or when not recorded.
  final DateTime? transferDate;

  /// Catalog code of the moved container.
  final String? containerType;
  final int deliveredQuantity;
  final int returnedQuantity;

  /// An off-route sale or rental delivery, or an off-route payment that did
  /// not settle a sale, of [now]'s day that still counts: the driver can
  /// cancel it from the profile. A visit's records are cancelled from the
  /// visit. A rental delivery the server refused is not.
  bool isCancellableOn(DateTime now) =>
      !isCancelled &&
      !isRejected &&
      visitId == null &&
      switch (type) {
        CustomerRecordType.sale || CustomerRecordType.rentalDelivery => true,
        CustomerRecordType.payment => saleId == null,
        CustomerRecordType.visit ||
        CustomerRecordType.containerMovement => false,
      } &&
      isSameDay(date, now);
}
