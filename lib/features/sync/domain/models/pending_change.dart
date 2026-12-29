import 'package:flutter/foundation.dart';

/// Record types the delivery driver can change offline.
enum PendingEntity {
  customer('customer'),
  routeStop('route_stop'),
  visit('visit'),
  containerMovement('container_movement'),
  sale('sale'),
  payment('payment'),
  customerAgreement('customer_agreement'),

  /// An address added or changed from the customer profile; the customer
  /// push still carries the primary address of a new or edited customer.
  customerAddress('customer_address'),

  /// A delivery preference added or changed from the wizard or the profile;
  /// the customer push does not carry preferences.
  customerPreference('customer_preference'),

  /// The cancellation of a sale; its entity id is the sale's id.
  saleCancellation('sale_cancellation'),

  /// The cancellation of a payment; its entity id is the payment's id.
  paymentCancellation('payment_cancellation'),

  /// A debt or container custody the driver counted and corrected.
  balanceCorrection('balance_correction'),

  /// The driver's order of the stops of a route for the day; its entity id
  /// is the route's id and its payload holds the snapshot.
  routeStopOrder('route_stop_order'),

  /// The driver's order of the customers of a weekday folder (FT7 S5); its
  /// entity id is the folder day (1 = Monday … 6 = Saturday) and its
  /// payload holds the whole order by customer server id.
  folderOrder('folder_order'),

  /// The driver ended a customer's rental subscription; its entity id is
  /// the subscription's local id and its payload holds the ending.
  customerRentalEnding('customer_rental_ending'),

  /// The driver started a customer's rental; its entity id is the rental's
  /// local id and its payload holds when and in which visit.
  customerRentalStart('customer_rental_start'),

  /// The driver loaded the charge day of an undated rental; its entity id
  /// is the rental's local id and its payload holds the day.
  customerRentalSchedule('customer_rental_schedule'),

  /// A visit the driver rescheduled to another day; its entity id is the
  /// scheduled visit's id.
  scheduledVisit('scheduled_visit'),

  /// Units delivered fully paid with the customer's units in favor, with no
  /// sale (S1); its entity id is the rental delivery's id and its payload
  /// holds the lines.
  rentalDelivery('rental_delivery'),

  /// The cancellation of a rental delivery; its entity id is the rental
  /// delivery's id.
  rentalDeliveryCancellation('rental_delivery_cancellation'),

  /// The driver changed how many dispensers a rental covers (S15); its
  /// entity id is the change's id (`customer_rental_quantity_changes`).
  customerRentalQuantityChange('customer_rental_quantity_change'),

  /// Money the driver spent during the day (S2, #16); its entity id is the
  /// expense's id. An insert, or an edit before the push.
  driverExpense('driver_expense'),

  /// The cancellation of a pushed driver expense; its entity id is the
  /// expense's id.
  driverExpenseCancellation('driver_expense_cancellation'),

  /// Whole periods of a rental paid ahead (S6, #7); its entity id is the
  /// prepayment's id.
  rentalPrepayment('rental_prepayment'),

  /// The cancellation of a pushed rental prepayment; its entity id is the
  /// prepayment's id.
  rentalPrepaymentCancellation('rental_prepayment_cancellation');

  const PendingEntity(this.wireName);

  final String wireName;

  static PendingEntity fromWire(String value) =>
      values.firstWhere((e) => e.wireName == value);
}

enum PendingAction {
  insert('insert'),
  update('update'),
  delete('delete');

  const PendingAction(this.wireName);

  final String wireName;

  static PendingAction fromWire(String value) =>
      values.firstWhere((e) => e.wireName == value);
}

enum PendingStatus {
  pending('pending'),
  sent('sent'),
  rejected('rejected'),

  /// The server applied nothing: it holds newer values for every field the
  /// record carried. The device shows the server's values again.
  outdated('outdated'),

  /// An edit of a customer assigned to another driver: the server applied
  /// nothing and holds it for the admin's approval, whose decision never
  /// reaches this device. The row keeps the values the driver sent.
  awaitingApproval('awaiting_approval'),

  /// A rejected or outdated change the driver already read and put away.
  /// Its row stays in the queue: the pull still treats it as rejected.
  dismissed('dismissed');

  const PendingStatus(this.wireName);

  final String wireName;

  static PendingStatus fromWire(String value) =>
      values.firstWhere((e) => e.wireName == value);
}

/// What the device did with the local row of a rejected change.
enum RejectionRollback {
  /// The row shows the last values the server was known to hold.
  restored('restored'),

  /// The row was created on the device and the server never stored it.
  deleted('deleted'),

  /// The row keeps its local values: no server values were known, newer
  /// changes of it wait to be sent, or other records reference it.
  kept('kept');

  const RejectionRollback(this.wireName);

  final String wireName;

  static RejectionRollback? fromWire(Object? value) =>
      values.where((r) => r.wireName == value).firstOrNull;
}

/// One local mutation waiting to reach (or already handled by) the server.
@immutable
class PendingChange {
  const PendingChange({
    required this.id,
    required this.entity,
    required this.entityId,
    required this.action,
    required this.status,
    required this.createdAt,
    this.payload,
    this.rejectionReason,
  });

  /// Monotonic position in the queue; defines the order of creation.
  final int id;
  final PendingEntity entity;

  /// UUID of the changed record.
  final String entityId;
  final PendingAction action;
  final Map<String, dynamic>? payload;
  final PendingStatus status;
  final String? rejectionReason;
  final DateTime createdAt;

  /// Payload key of an edit listing the wire fields it changed, compared
  /// with the stored row before the write: `{'fields': ['phone_number']}`.
  /// A customer's address fields carry an `address.` prefix
  /// (`address.visual_reference`).
  static const changedFieldsKey = 'fields';

  /// The wire fields this edit changed, or null when they are unknown: an
  /// insert, or an edit queued by a version that did not record them. A
  /// record with unknown fields travels whole.
  Set<String>? get changedFields {
    if (action != PendingAction.update) return null;
    final fields = payload?[changedFieldsKey];
    return fields is List ? {for (final f in fields) f as String} : null;
  }

  /// Payload key of a rejected change holding the values the server
  /// refused, by wire name, so they can be shown after the row was rolled
  /// back: `{'day_of_week': 4, 'time_window_start': '14:00',
  /// 'time_window_end': '16:00', 'enabled': true}`. An edit that names its
  /// [changedFields] keeps only those.
  static const rejectedValuesKey = 'rejected_values';

  /// Payload key of a rejected change holding its [RejectionRollback].
  static const rollbackKey = 'rollback';

  /// What happened to the local row of this rejected change, or null when
  /// the device did not record it.
  RejectionRollback? get rollback =>
      RejectionRollback.fromWire(payload?[rollbackKey]);

  /// The fields any of [changes] changed, or null when any of them is
  /// unknown.
  static Set<String>? changedFieldsOf(Iterable<PendingChange> changes) {
    final union = <String>{};
    for (final change in changes) {
      final fields = change.changedFields;
      if (fields == null) return null;
      union.addAll(fields);
    }
    return union;
  }
}
