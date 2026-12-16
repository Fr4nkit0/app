import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/features/rentals/domain/models/rental_delivery.dart';
import 'package:app/features/rentals/domain/models/units_in_favor.dart';
import 'package:app/features/rentals/presentation/providers/rental_delivery_providers.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:uuid/uuid.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/payments/domain/transfer_date.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/domain/models/sale_draft_state.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/presentation/providers/register_sale_usecase_provider.dart';

class SaleDraft extends Notifier<SaleDraftState> {
  /// Keeps [SaleDraftState.customerBalance] on the selected customer's
  /// account; null while no customer is followed.
  ProviderSubscription<AsyncValue<int>>? _balance;

  /// Keeps [SaleDraftState.unitsInFavor] on the selected customer's units;
  /// null while none are followed (always with the rental subscription
  /// off).
  ProviderSubscription<AsyncValue<List<UnitsInFavor>>>? _units;

  /// Keeps [SaleDraftState.rentalProducts] on the products the selected
  /// customer's active rentals include; null while none are followed
  /// (always with RENTAL_PREPAYMENTS or rental deliveries off).
  ProviderSubscription<AsyncValue<Set<String>>>? _rentalProducts;

  @override
  SaleDraftState build() => const SaleDraftState();

  /// The lines go when the customer changes, since they were priced with
  /// the previous customer's agreements. The draft follows the customer's
  /// account from then on, so the credit in their favor is applied (S2);
  /// their snapshot balance stands in until the account loads.
  void selectCustomer(Customer customer, {String? visitId}) {
    final previous = state.customer;
    if (previous != null && previous.id != customer.id) clearCustomer();
    final same = previous?.id == customer.id;
    state = state.copyWith(
      customer: customer,
      visitId: visitId,
      customerBalance: same ? null : customer.debtAmount,
    );
    if (!same || _balance == null) _followBalance(customer.id);
    if (!same || _units == null) _followUnits(customer.id);
  }

  /// Follows the customer's units in favor, taken automatically by the
  /// lines of their products (S13).
  void _followUnits(String customerId) {
    _stopFollowingUnits();
    _units = ref.listen<AsyncValue<List<UnitsInFavor>>>(
      customerUnitsInFavorProvider(customerId),
      (_, next) {
        final units = next.value;
        if (units == null || state.customer?.id != customerId) return;
        _setAndRestartAmounts(
          state.copyWith(
            unitsInFavor: {for (final u in units) u.productId: u.units},
          ),
        );
      },
      fireImmediately: true,
    );
    if (_takesRentalUnitsBeyondBalance) _followRentalProducts(customerId);
  }

  /// Whether a line of a product the customer's active rental includes
  /// takes every unit on the rental, beyond the units in favor (S6 D5,
  /// L14): with RENTAL_PREPAYMENTS on, and rental deliveries on to record
  /// them as one.
  bool get _takesRentalUnitsBeyondBalance =>
      ref.read(rentalPrepaymentsEnabledProvider) &&
      ref.read(rentalDeliveriesEnabledProvider);

  void _followRentalProducts(String customerId) {
    _rentalProducts = ref.listen<AsyncValue<Set<String>>>(
      customerRentalIncludedProductsProvider(customerId),
      (_, next) {
        final products = next.value;
        if (products == null || state.customer?.id != customerId) return;
        _setAndRestartAmounts(state.copyWith(rentalProducts: products));
      },
      fireImmediately: true,
    );
  }

  void _stopFollowingUnits() {
    _units?.close();
    _units = null;
    _rentalProducts?.close();
    _rentalProducts = null;
  }

  /// Sets [next], whose amount due may differ: a cash or transfer amount
  /// starts again at it.
  void _setAndRestartAmounts(SaleDraftState next) {
    if (next.amountDue == state.amountDue) {
      state = next;
      return;
    }
    final singleMethod =
        next.paymentMethod == PaymentMethod.cash ||
        next.paymentMethod == PaymentMethod.transfer;
    state = next.copyWith(
      clearCashAmount: singleMethod,
      clearTransferAmount: singleMethod,
    );
  }

  /// Whether this sale takes the customer's units in favor; on by default.
  void setUseUnitsInFavor(bool use) {
    if (state.useUnitsInFavor == use) return;
    _setAndRestartAmounts(state.copyWith(useUnitsInFavor: use));
  }

  void _followBalance(String customerId) {
    _stopFollowingBalance();
    _balance = ref.listen<AsyncValue<int>>(
      customerBalanceProvider(customerId),
      (_, next) {
        final balance = next.value;
        if (balance == null || state.customer?.id != customerId) return;
        state = state.copyWith(customerBalance: balance);
      },
      fireImmediately: true,
    );
  }

  void _stopFollowingBalance() {
    _balance?.close();
    _balance = null;
  }

  /// Lines were priced for the previous customer's agreements, so they go
  /// with it, and so does its balance.
  void clearCustomer() {
    _stopFollowingBalance();
    _stopFollowingUnits();
    state = state.copyWith(
      clearCustomer: true,
      clearRouteStopId: true,
      items: const [],
      returnedContainers: const {},
      skeletonDelivered: 0,
      skeletonReturned: 0,
      customerBalance: 0,
      unitsInFavor: const {},
      useUnitsInFavor: true,
      rentalProducts: const {},
    );
  }

  static const maxQuantity = 999;

  void setQuantity(SaleItem item, int requested) {
    final quantity = requested.clamp(0, maxQuantity);
    if (quantity > 0 && !item.product.hasPrice) return;
    List<SaleItem> newItems;
    if (quantity <= 0) {
      newItems = state.items
          .where((i) => i.product.id != item.product.id)
          .toList();
    } else {
      final existing = state.items.indexWhere(
        (i) => i.product.id == item.product.id,
      );
      if (existing >= 0) {
        final updated = List.of(state.items);
        updated[existing] = SaleItem(product: item.product, quantity: quantity);
        newItems = updated;
      } else {
        newItems = [
          ...state.items,
          SaleItem(product: item.product, quantity: quantity),
        ];
      }
    }

    // No container return is assumed from the deliveries: the driver
    // counts them from 0 at the sale close (S5). A cash or transfer amount
    // starts again at the new amount due.
    final singleMethod =
        state.paymentMethod == PaymentMethod.cash ||
        state.paymentMethod == PaymentMethod.transfer;
    state = state.copyWith(
      items: newItems,
      clearCashAmount: singleMethod,
      clearTransferAmount: singleMethod,
    );
  }

  /// Brings the lines to the customer's current prices: an agreement created
  /// changed or deleted during the sale applies to what is already loaded.
  /// A line left without a price (its agreement is gone and the product has
  /// no list price) leaves the sale, since it cannot be sold; a line whose
  /// product is not in [products] stays as it was.
  void repriceItems(List<Product> products) {
    final current = {for (final p in products) p.id: p};
    final items = <SaleItem>[];
    var repriced = false;
    for (final item in state.items) {
      final product = current[item.product.id];
      if (product == null || !_pricedDifferently(item.product, product)) {
        items.add(item);
        continue;
      }
      repriced = true;
      if (product.hasPrice) {
        items.add(SaleItem(product: product, quantity: item.quantity));
      }
    }
    if (!repriced) return;
    // A cash or transfer amount starts again at the new amount due.
    final singleMethod =
        state.paymentMethod == PaymentMethod.cash ||
        state.paymentMethod == PaymentMethod.transfer;
    state = state.copyWith(
      items: items,
      clearCashAmount: singleMethod,
      clearTransferAmount: singleMethod,
    );
  }

  static bool _pricedDifferently(Product a, Product b) =>
      a.price != b.price ||
      a.agreementId != b.agreementId ||
      a.agreementUuid != b.agreementUuid;

  void setReturnedQuantity(String type, int quantity) {
    if (quantity < 0) return;
    final updated = Map<String, int>.from(state.returnedContainers);
    updated[type] = quantity;
    state = state.copyWith(returnedContainers: updated);
  }

  /// The containers taken back with this sale, by container code, replacing
  /// any set before; negative quantities are dropped. Any type may come
  /// back, delivered in this sale or not (S3). Skeletons go apart, see
  /// [setSkeletonReturned].
  void setReturnedContainers(Map<String, int> returns) {
    state = state.copyWith(
      returnedContainers: Map.unmodifiable({
        for (final MapEntry(:key, :value) in returns.entries)
          if (value >= 0) key: value,
      }),
    );
  }

  /// Skeletons lent with this sale, from 0 to [maxQuantity].
  void setSkeletonDelivered(int quantity) {
    state = state.copyWith(skeletonDelivered: quantity.clamp(0, maxQuantity));
  }

  /// Skeletons taken back with this sale, from 0 to [maxQuantity]; the
  /// screen stops it at the customer's skeleton balance.
  void setSkeletonReturned(int quantity) {
    state = state.copyWith(skeletonReturned: quantity.clamp(0, maxQuantity));
  }

  void setPaymentMethod(PaymentMethod method) {
    // Always clear split amounts when changing method.
    // If the new method is mixed, the user will fill them in; if not, they are stale.
    state = state.copyWith(
      paymentMethod: method,
      clearCashAmount: true,
      clearTransferAmount: true,
      // The QR charges a transfer part: gone with it.
      chargeTransferByQr: state.chargeTransferByQr && _hasTransferPart(method),
    );
  }

  static bool _hasTransferPart(PaymentMethod? method) =>
      method == PaymentMethod.transfer || method == PaymentMethod.mixed;

  /// Charges the transfer part with a Mercado Pago QR instead of recording
  /// it by hand (S2, S3); only with a transfer or mixed payment.
  void setChargeTransferByQr(bool charge) {
    if (charge && !_hasTransferPart(state.paymentMethod)) return;
    state = state.copyWith(chargeTransferByQr: charge);
  }

  /// What the customer hands over on a cash or transfer sale: below the
  /// amount due the rest stays as their debt, above it the rest pays previous
  /// debt and then stays as credit (S2). Null (an empty or invalid amount)
  /// counts as 0, which cannot confirm.
  void setCollectedAmount(int? amount) {
    final collected = amount ?? 0;
    switch (state.paymentMethod) {
      case PaymentMethod.cash:
        state = state.copyWith(cashAmount: collected);
      case PaymentMethod.transfer:
        state = state.copyWith(transferAmount: collected);
      case _:
        return;
    }
  }

  void setMixedAmounts({int? cash, int? transfer}) {
    state = state.copyWith(cashAmount: cash, transferAmount: transfer);
  }

  /// The day the transfer part was made or notified (S1, #15).
  void setTransferDate(DateTime day) {
    state = state.copyWith(transferDate: TransferDate.dayOf(day));
  }

  /// Saves the draft: a sale, or a rental delivery when
  /// [saleIsRentalDeliveryProvider] says so (S1), which needs no payment
  /// method. Resolves to the saved sale's id; null when nothing was saved
  /// or a rental delivery was.
  ///
  /// With the transfer part by QR ([SaleDraftState.chargesTransferByQr],
  /// S4, S10) that part stays as debt until the link is paid: the sale is
  /// saved as Fiado, or as a partial cash sale of the cash part of a mixed
  /// payment; never with a transfer payment.
  Future<String?> commit() async {
    final draft = state;
    if (_isRentalDelivery(draft)) {
      await _commitRentalDelivery(draft);
      return null;
    }
    if (!draft.canConfirm) return null;

    final sale = draft.chargesTransferByQr ? _qrSale(draft) : _sale(draft);

    final movements = draft.toContainerMovements(
      draft.customer!.id,
      draft.visitId,
    );

    // A failed sale throws and keeps the draft so the driver can retry.
    await ref
        .read(registerSaleUseCaseProvider)
        .execute(
          sale,
          containerMovements: movements,
          debtAmount: draft.extraReceived,
        );

    // The customer balance moves with the sale and its settling payments
    // (see CustomerAccount); nothing to update here.

    _stopFollowingBalance();
    _stopFollowingUnits();
    state = const SaleDraftState();
    return sale.id;
  }

  /// The sale of [draft] whose transfer part goes by QR: what is handed
  /// over on the spot is only the cash part, if any.
  Sale _qrSale(SaleDraftState draft) {
    final cash = draft.qrCashPart;
    return Sale(
      id: const Uuid().v4(),
      customer: draft.customer!,
      items: draft.lines,
      total: draft.total,
      paymentMethod: cash > 0 ? PaymentMethod.cash : PaymentMethod.credit,
      date: DateTime.now(),
      cashAmount: cash > 0 ? cash : null,
      visitId: draft.visitId,
      creditApplied: draft.creditApplied,
    );
  }

  /// The sale of [draft] paid on the spot by its method, or not at all.
  Sale _sale(SaleDraftState draft) {
    final method = draft.paymentMethod!;
    final isMixed = method == PaymentMethod.mixed;
    // A cash or transfer sale carries its amount only when partial; paid in
    // full, with or without money beyond it, it is saved as before and the
    // use case books the extra on the customer's account.
    final partial = draft.isPartialPayment;
    // Only with the flag on and a transfer part: the day chosen, or today.
    final datesTransfer =
        ref.read(transferDateEnabledProvider) &&
        (method == PaymentMethod.transfer || isMixed);

    return Sale(
      id: const Uuid().v4(),
      customer: draft.customer!,
      // With the units each line takes from the customer's units in favor.
      items: draft.lines,
      total: draft.total,
      paymentMethod: method,
      date: DateTime.now(),
      cashAmount: isMixed || (partial && method == PaymentMethod.cash)
          ? draft.cashAmount
          : null,
      transferAmount: isMixed || (partial && method == PaymentMethod.transfer)
          ? draft.transferAmount
          : null,
      visitId: draft.visitId,
      creditApplied: draft.creditApplied,
      transferDate: datesTransfer
          ? draft.transferDate ?? TransferDate.dayOf(ref.read(clockProvider)())
          : null,
    );
  }

  bool _isRentalDelivery(SaleDraftState draft) =>
      ref.read(rentalDeliveriesEnabledProvider) &&
      draft.customer != null &&
      draft.isFullyPrepaid;

  /// Records [draft] as a rental delivery: every unit from the units in
  /// favor, so no sale, no payment and no account entry (S1). Its
  /// containers move with it, as with a sale.
  Future<void> _commitRentalDelivery(SaleDraftState draft) async {
    final customerId = draft.customer!.id;
    final delivery = RentalDelivery(
      id: const Uuid().v4(),
      customerId: customerId,
      date: ref.read(clockProvider)(),
      visitId: draft.visitId,
      lines: [
        for (final line in draft.lines)
          RentalDeliveryLine(
            productId: line.product.id,
            quantity: line.quantity,
          ),
      ],
    );

    // A failed delivery throws and keeps the draft so the driver can retry.
    await ref
        .read(registerRentalDeliveryUseCaseProvider)
        .execute(
          delivery,
          containerMovements: draft.toContainerMovements(
            customerId,
            draft.visitId,
          ),
        );

    _stopFollowingBalance();
    _stopFollowingUnits();
    state = const SaleDraftState();
  }

  /// Safe after the provider is gone: a pushed sale screen resets the draft
  /// a microtask after it is disposed, maybe with the whole app torn down.
  void reset() {
    if (!ref.mounted) return;
    _stopFollowingBalance();
    _stopFollowingUnits();
    state = const SaleDraftState();
  }
}

// NOT autoDispose — draft must survive navigation between steps
final saleDraftProvider = NotifierProvider<SaleDraft, SaleDraftState>(
  SaleDraft.new,
);

/// Whether confirming the draft records a rental delivery instead of a sale
/// (S1): rental deliveries are on and every unit comes from the customer's
/// units in favor. A mixed draft stays a sale.
final saleIsRentalDeliveryProvider = Provider<bool>(
  (ref) =>
      ref.watch(rentalDeliveriesEnabledProvider) &&
      ref.watch(
        saleDraftProvider.select(
          (draft) => draft.customer != null && draft.isFullyPrepaid,
        ),
      ),
);
