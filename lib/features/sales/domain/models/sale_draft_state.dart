import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/received_breakdown.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/inventory/domain/custody.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:uuid/uuid.dart';

class SaleDraftState {
  final Customer? customer;
  final String? visitId;
  final List<SaleItem> items;
  final PaymentMethod? paymentMethod;

  /// The cash part of a mixed payment, or what the customer hands over on a
  /// cash sale; null on a cash sale means its whole [amountDue] (see
  /// [collectedAmount]).
  final int? cashAmount;

  /// The transfer part of a mixed payment, or what the customer hands over
  /// on a transfer sale; null on a transfer sale means its whole
  /// [amountDue].
  final int? transferAmount;

  /// The day the transfer part was made or notified, chosen by the driver
  /// (S1, #15); null means the sale's day.
  final DateTime? transferDate;
  final Map<String, int> returnedContainers;

  /// Skeletons ([ContainerType.skeletonCode]) lent with this sale. No sale
  /// line carries them: the driver sets them by hand.
  final int skeletonDelivered;

  /// Skeletons taken back with this sale; not capped by the customer's
  /// custody, the office corrects a balance below zero.
  final int skeletonReturned;

  /// The [customer]'s account before this sale, unclamped: positive is
  /// debt, negative is credit in their favor. 0 without a customer.
  final int customerBalance;

  /// The [customer]'s units in favor by local product id (S13); empty
  /// without a customer.
  final Map<String, int> unitsInFavor;

  /// Whether the [unitsInFavor] are taken in this sale; the driver can turn
  /// it off for the sale.
  final bool useUnitsInFavor;

  /// The products the [customer]'s active rentals include (the bidones), by
  /// local id: every unit of them goes on the rental, beyond the
  /// [unitsInFavor], which then go below zero (S6 D5). Empty without a
  /// customer or with RENTAL_PREPAYMENTS off.
  final Set<String> rentalProducts;

  /// Whether the driver chose to charge the transfer part with a Mercado
  /// Pago QR (S2, S4): the sale is saved with that part as debt and the
  /// link is asked for it afterwards. Only meaningful with a transfer or
  /// mixed payment; see [chargesTransferByQr].
  final bool chargeTransferByQr;

  const SaleDraftState({
    this.customer,
    this.visitId,
    this.items = const [],
    this.paymentMethod,
    this.cashAmount,
    this.transferAmount,
    this.transferDate,
    this.returnedContainers = const {},
    this.skeletonDelivered = 0,
    this.skeletonReturned = 0,
    this.customerBalance = 0,
    this.unitsInFavor = const {},
    this.useUnitsInFavor = true,
    this.rentalProducts = const {},
    this.chargeTransferByQr = false,
  });

  /// The methods paid on the spot: the money handed over pays the sale and,
  /// beyond it, previous debt (S2).
  static const debtMethods = {
    PaymentMethod.cash,
    PaymentMethod.transfer,
    PaymentMethod.mixed,
  };

  SaleDraftState copyWith({
    Customer? customer,
    String? visitId,
    List<SaleItem>? items,
    PaymentMethod? paymentMethod,
    int? cashAmount,
    int? transferAmount,
    DateTime? transferDate,
    Map<String, int>? returnedContainers,
    int? skeletonDelivered,
    int? skeletonReturned,
    int? customerBalance,
    Map<String, int>? unitsInFavor,
    bool? useUnitsInFavor,
    Set<String>? rentalProducts,
    bool? chargeTransferByQr,
    bool clearCustomer = false,
    bool clearRouteStopId = false,
    bool clearPaymentMethod = false,
    bool clearCashAmount = false,
    bool clearTransferAmount = false,
  }) {
    return SaleDraftState(
      customer: clearCustomer ? null : (customer ?? this.customer),
      visitId: clearRouteStopId ? null : (visitId ?? this.visitId),
      items: items ?? this.items,
      paymentMethod: clearPaymentMethod
          ? null
          : (paymentMethod ?? this.paymentMethod),
      cashAmount: clearCashAmount ? null : (cashAmount ?? this.cashAmount),
      transferAmount: clearTransferAmount
          ? null
          : (transferAmount ?? this.transferAmount),
      transferDate: transferDate ?? this.transferDate,
      returnedContainers: returnedContainers ?? this.returnedContainers,
      skeletonDelivered: skeletonDelivered ?? this.skeletonDelivered,
      skeletonReturned: skeletonReturned ?? this.skeletonReturned,
      customerBalance: customerBalance ?? this.customerBalance,
      unitsInFavor: unitsInFavor ?? this.unitsInFavor,
      useUnitsInFavor: useUnitsInFavor ?? this.useUnitsInFavor,
      rentalProducts: rentalProducts ?? this.rentalProducts,
      chargeTransferByQr: chargeTransferByQr ?? this.chargeTransferByQr,
    );
  }

  /// Nothing the driver would miss: no customer and no lines.
  bool get isEmpty => customer == null && items.isEmpty;

  /// Leaving the sale asks first only when products were loaded; a chosen
  /// customer alone is not worth a prompt.
  bool get needsDiscardConfirmation => items.isNotEmpty;

  /// The [items] with the units each one takes from the [unitsInFavor]
  /// (S4, S13): all it can up to its quantity, or every unit of a
  /// [rentalProducts] line (S6 D5), unless the driver turned them off.
  /// What the sale records and charges.
  List<SaleItem> get lines => [
    for (final item in items) item.withPrepaid(_prepaidFor(item)),
  ];

  int _prepaidFor(SaleItem item) {
    if (!useUnitsInFavor) return 0;
    if (rentalProducts.contains(item.product.id)) return item.quantity;
    final units = unitsInFavor[item.product.id] ?? 0;
    if (units <= 0) return 0;
    return units < item.quantity ? units : item.quantity;
  }

  /// The units this sale takes from the customer's units in favor.
  int get prepaidUnits =>
      lines.fold(0, (sum, line) => sum + line.prepaidQuantity);

  /// Whether every unit of every line comes from the customer's units in
  /// favor: nothing is charged (S1). False without lines.
  bool get isFullyPrepaid =>
      items.isNotEmpty &&
      lines.every((line) => line.prepaidQuantity == line.quantity);

  /// Whether any line could take units in favor, so the driver is offered
  /// to turn them off (or on again).
  bool get hasUnitsInFavorToApply => items.any(
    (item) =>
        (unitsInFavor[item.product.id] ?? 0) > 0 ||
        rentalProducts.contains(item.product.id),
  );

  /// The units in favor each product with prepaid units is left with after
  /// this sale, by local id; below zero when a [rentalProducts] line takes
  /// more than the customer holds ("Debe N bidones", S6 D5).
  Map<String, int> get unitsInFavorAfter => {
    for (final line in lines)
      if (line.prepaidQuantity > 0)
        line.product.id:
            (unitsInFavor[line.product.id] ?? 0) - line.prepaidQuantity,
  };

  /// What the sale charges: the units not prepaid at their unit price.
  int get total => lines.fold(0, (sum, line) => sum + line.subtotal);

  int get mixedTotal => (cashAmount ?? 0) + (transferAmount ?? 0);

  /// The customer's credit in favor this sale consumes first, whatever the
  /// method (S2): all of it up to the [total].
  int get creditApplied {
    if (customerBalance >= 0) return 0;
    final credit = -customerBalance;
    return credit < total ? credit : total;
  }

  /// What is left of the [total] once the [creditApplied] is consumed: what
  /// the customer pays on the spot or owes.
  int get amountDue => total - creditApplied;

  /// What the customer hands over: a cash or transfer sale's amount (the
  /// whole [amountDue] until the driver changes it), the sum of a mixed
  /// payment's parts; 0 for credit and route.
  int get collectedAmount => switch (paymentMethod) {
    PaymentMethod.cash => cashAmount ?? amountDue,
    PaymentMethod.transfer => transferAmount ?? amountDue,
    PaymentMethod.mixed => mixedTotal,
    PaymentMethod.credit || PaymentMethod.route || null => 0,
  };

  /// What the customer hands over beyond the [amountDue]: it pays previous
  /// debt and, past the whole debt, stays as credit in their favor (S2).
  /// 0 for credit and route and for a partial payment.
  int get extraReceived {
    if (!debtMethods.contains(paymentMethod)) return 0;
    // The QR charges exactly what the sale owes (S10).
    if (chargesTransferByQr) return 0;
    final extra = collectedAmount - amountDue;
    return extra > 0 ? extra : 0;
  }

  /// How [collectedAmount] splits between the sale, the previous debt and
  /// credit for an account at [balance] before this sale; the
  /// [creditApplied] is consumed first, so the money is measured against
  /// the [amountDue].
  ReceivedBreakdown receivedBreakdown(int balance) => ReceivedBreakdown.of(
    received: collectedAmount,
    saleTotal: amountDue,
    balance: balance + creditApplied,
  );

  /// What the customer is left owing from this sale paid on the spot
  /// ([amountDue] − [collectedAmount]); 0 for credit and route, which are
  /// not paid on the spot.
  int get unpaidAmount {
    if (!debtMethods.contains(paymentMethod)) return 0;
    final unpaid = amountDue - collectedAmount;
    return unpaid > 0 ? unpaid : 0;
  }

  /// Whether the customer pays part of the sale on the spot and owes the
  /// rest; a mixed payment with nothing typed yet is not partial.
  bool get isPartialPayment => collectedAmount > 0 && unpaidAmount > 0;

  /// Whether the transfer part goes by Mercado Pago QR: chosen, with a
  /// transfer or mixed payment.
  bool get chargesTransferByQr =>
      chargeTransferByQr &&
      (paymentMethod == PaymentMethod.transfer ||
          paymentMethod == PaymentMethod.mixed);

  /// The cash handed over on the spot when the transfer part goes by QR:
  /// the cash part of a mixed payment, nothing on a transfer.
  int get qrCashPart =>
      paymentMethod == PaymentMethod.mixed ? (cashAmount ?? 0) : 0;

  /// What the QR charges (S10): the [amountDue] minus the [qrCashPart],
  /// whatever transfer amount was typed; 0 without the QR, or when the cash
  /// leaves nothing for it.
  int get qrAmount {
    if (!chargesTransferByQr) return 0;
    final amount = amountDue - qrCashPart;
    return amount > 0 ? amount : 0;
  }

  /// A sale paid on the spot needs something handed over unless the credit
  /// applied covers it all; any amount above the [amountDue] pays previous
  /// debt or stays as credit. With the transfer part by QR, the QR must
  /// have something to charge.
  bool get isValidPayment => switch (paymentMethod) {
    null => false,
    _ when chargesTransferByQr => qrAmount > 0 && qrCashPart >= 0,
    PaymentMethod.cash ||
    PaymentMethod.transfer ||
    PaymentMethod.mixed => collectedAmount > 0 || amountDue == 0,
    PaymentMethod.credit || PaymentMethod.route => true,
  };

  /// What a mixed payment still lacks to cover the [amountDue]; negative
  /// when it hands over more.
  int get remaining =>
      paymentMethod == PaymentMethod.mixed ? (amountDue - mixedTotal) : 0;

  bool get canProceedToStep3 => customer != null && items.isNotEmpty;

  bool get canConfirm =>
      customer != null &&
      items.isNotEmpty &&
      paymentMethod != null &&
      isValidPayment;

  /// The sale lines as container deliveries, for the custody rules.
  Iterable<({String? containerType, int quantity})> get containerDeliveries =>
      items.map(
        (item) => (
          containerType: item.product.containerType,
          quantity: item.quantity,
        ),
      );

  List<ContainerMovement> toContainerMovements(
    String customerId,
    String? visitId,
  ) {
    final deliveredByType = deliveredByContainerType(containerDeliveries);
    const skeleton = ContainerType.skeletonCode;
    final returnedByType = {
      ...returnedContainers,
      if (skeletonReturned > 0)
        skeleton: (returnedContainers[skeleton] ?? 0) + skeletonReturned,
    };
    if (skeletonDelivered > 0) {
      deliveredByType[skeleton] =
          (deliveredByType[skeleton] ?? 0) + skeletonDelivered;
    }
    final movements = <ContainerMovement>[];
    for (final type in {...deliveredByType.keys, ...returnedByType.keys}) {
      final delivered = deliveredByType[type] ?? 0;
      final returned = returnedByType[type] ?? 0;
      if (delivered > 0 || returned > 0) {
        movements.add(
          ContainerMovement(
            id: const Uuid().v4(),
            customerId: customerId,
            containerType: type,
            deliveredQuantity: delivered,
            returnedQuantity: returned,
            createdAt: DateTime.now(),
            visitId: visitId,
          ),
        );
      }
    }
    return movements;
  }
}
