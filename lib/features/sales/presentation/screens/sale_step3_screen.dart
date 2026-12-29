import 'dart:async';

import 'package:app/core/utils/money_formatter.dart';
import 'package:app/core/presentation/failure_message.dart';
import 'package:flutter/material.dart';
import 'package:app/core/widgets/product_glyph.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:app/features/rentals/domain/rental_summary.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/core/theme/sales_tokens.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:app/core/widgets/screen_header.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale_draft_state.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/presentation/widgets/payment_method_icon.dart';
import 'package:app/features/sales/presentation/widgets/sale_bottle_debt_callout.dart';
import 'package:app/features/sales/presentation/providers/sale_draft_provider.dart';
import 'package:app/core/widgets/core_horizontal_stepper.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/inventory/domain/custody.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/domain/models/customer_container_balance.dart';
import 'package:app/features/inventory/presentation/widgets/container_return_dialog.dart';
import 'package:app/features/inventory/presentation/widgets/skeleton_exchange.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/features/payment_links/domain/payment_link_charge.dart';
import 'package:app/features/payment_links/presentation/payment_link_screen.dart';
import 'package:app/features/payment_links/presentation/providers/payment_link_providers.dart';
import 'package:app/features/payments/domain/transfer_date.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/payments/presentation/widgets/amount_field.dart';
import 'package:app/features/payments/presentation/widgets/transfer_date_field.dart';
import 'package:app/features/sales/presentation/widgets/confirm_credit_sale.dart';
import 'package:app/features/sales/presentation/widgets/partial_payment.dart';
import 'package:app/features/sales/presentation/widgets/received_breakdown_note.dart';

class SaleStep3Screen extends ConsumerWidget {
  const SaleStep3Screen({super.key});

  static const chargeTransferByQrKey = Key('sale-step3-charge-transfer-by-qr');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final draft = ref.watch(saleDraftProvider);
    // The Mercado Pago QR is offered only with the flag on and the device
    // online, checked when the step opens (S2); until then, not offered.
    final mercadoPagoAvailable =
        ref.watch(mercadoPagoAvailableProvider).value ?? false;
    // Not available (anymore): the transfer goes by hand, as without the QR.
    ref.listen(mercadoPagoAvailableProvider, (_, next) {
      if (next.value == false &&
          ref.read(saleDraftProvider).chargeTransferByQr) {
        ref.read(saleDraftProvider.notifier).setChargeTransferByQr(false);
      }
    });
    // Every unit from the units in favor: a rental delivery, with no payment
    // method (S1).
    final isRentalDelivery = ref.watch(saleIsRentalDeliveryProvider);
    // The balance comes from the customer account, unclamped (negative:
    // credit in the customer's favor); the customer's snapshot stands in
    // until it loads.
    final customer = draft.customer;
    final balance = customer == null
        ? 0
        : ref.watch(customerBalanceProvider(customer.id)).value ??
              customer.debtAmount;

    final bottomInset = MediaQuery.of(context).viewPadding.bottom;

    return Scaffold(
      primary: false,
      backgroundColor: context.marilin.surface,
      body: Column(
        children: [
          Expanded(
            child: SafeArea(
              child: Column(
                children: [
                  // Header: back + title
                  _Header(
                    title: isRentalDelivery
                        ? 'Entrega de alquiler'
                        : 'Registrar Cobro',
                    customerName: draft.customer?.name ?? '',
                  ),
                  // Scrollable content
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            child: CoreHorizontalStepper(
                              steps: [
                                'Pedido',
                                isRentalDelivery ? 'Entrega' : 'Cobro',
                              ],
                              stepDescriptions: [
                                'Elegir productos',
                                isRentalDelivery
                                    ? 'Unidades a favor'
                                    : 'Registrar pago',
                              ],
                              layoutRow: true,
                              currentStep: 1,
                            ),
                          ),
                          const SizedBox(height: 20),
                          if (isRentalDelivery)
                            _RentalDeliveryBlock(draft: draft)
                          else
                            _TotalBlock(draft: draft, balance: balance),
                          // The bidones the customer is left owing (S6,
                          // field-test-8).
                          if (unitsOwedTotal(draft) > 0)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                              child: SaleBottleDebtCallout(
                                units: unitsOwedTotal(draft),
                              ),
                            ),
                          const SizedBox(height: 24),
                          // Payment method grid + mixed fields
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (!isRentalDelivery) ...[
                                  const _SectionLabel('Forma de pago'),
                                  const SizedBox(height: 10),
                                  _PaymentGrid(draft: draft),
                                  const SizedBox(height: 12),
                                  if (mercadoPagoAvailable)
                                    _QrTransferSection(
                                      draft: draft,
                                      onChanged: ref
                                          .read(saleDraftProvider.notifier)
                                          .setChargeTransferByQr,
                                    ),
                                  _CollectedAmountSection(
                                    draft: draft,
                                    balance: balance,
                                  ),
                                  // Progressive-disclosure mixed amounts
                                  _MixedAmountsSection(
                                    draft: draft,
                                    balance: balance,
                                  ),
                                  // Live remaining indicator
                                  if (draft.paymentMethod ==
                                          PaymentMethod.mixed &&
                                      !draft.chargesTransferByQr)
                                    _RemainingIndicator(
                                      draft: draft,
                                      balance: balance,
                                    ),
                                  _TransferDateSection(draft: draft),
                                  const SizedBox(height: 28),
                                ],
                                const _SectionLabel('Pedido'),
                                const SizedBox(height: 10),
                              ],
                            ),
                          ),
                          // Order detail
                          SaleStep3ClientCard(
                            draft: draft,
                            isRentalDelivery: isRentalDelivery,
                            onUseUnitsInFavorChanged: ref
                                .read(saleDraftProvider.notifier)
                                .setUseUnitsInFavor,
                          ),
                          _SkeletonSection(draft: draft),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          _Footer(
            draft: draft,
            balance: balance,
            isRentalDelivery: isRentalDelivery,
          ),
          SizedBox(height: bottomInset),
        ],
      ),
    );
  }
}

// ─── Skeleton ─────────────────────────────────────────────────────────────────

/// The soda crate lent or taken back with the sale; closed by default, since
/// most sales move none. Hidden while the catalog has no skeleton type.
/// Shows what is left on the truck of today's route, warning when the
/// delivery goes past it without blocking the sale.
class _SkeletonSection extends ConsumerWidget {
  const _SkeletonSection({required this.draft});

  final SaleDraftState draft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasSkeleton =
        ref
            .watch(containerTypesProvider)
            .value
            ?.any((t) => t.code == ContainerType.skeletonCode) ??
        false;
    final customerId = draft.customer?.id;
    if (!hasSkeleton || customerId == null) return const SizedBox.shrink();

    final balance =
        ref
            .watch(customerContainerBalancesProvider(customerId))
            .value
            ?.where((b) => b.containerType == ContainerType.skeletonCode)
            .fold<int>(0, (sum, b) => sum + b.quantity) ??
        0;
    final truck = ref.watch(truckSkeletonsProvider).value;
    final notifier = ref.read(saleDraftProvider.notifier);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: context.marilin.border),
          borderRadius: BorderRadius.circular(12),
        ),
        child: ExpansionTile(
          initiallyExpanded:
              draft.skeletonDelivered > 0 || draft.skeletonReturned > 0,
          shape: const Border(),
          collapsedShape: const Border(),
          leading: const Icon(Icons.add_circle_outline),
          title: const Text(
            'Esqueleto',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(skeletonBalanceLabel(balance)),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
          children: [
            if (truck != null)
              Align(
                alignment: Alignment.centerLeft,
                child: SkeletonTruckLabel(
                  truck: truck,
                  delivered: draft.skeletonDelivered,
                  returned: draft.skeletonReturned,
                ),
              ),
            SkeletonExchange(
              delivered: draft.skeletonDelivered,
              returned: draft.skeletonReturned,
              balance: balance,
              onDeliveredChanged: notifier.setSkeletonDelivered,
              onReturnedChanged: notifier.setSkeletonReturned,
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Header ───────────────────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  const _Header({required this.title, required this.customerName});

  final String title;
  final String customerName;

  @override
  Widget build(BuildContext context) {
    return ScreenHeader(
      title: title,
      subtitle: customerName,
      onBackPressed: () => Navigator.of(context).pop(),
    );
  }
}

// ─── Total block ──────────────────────────────────────────────────────────────

class _TotalBlock extends StatelessWidget {
  const _TotalBlock({required this.draft, required this.balance});

  final SaleDraftState draft;

  /// The customer account before this sale; negative is credit.
  final int balance;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<SalesTokens>()!;
    final muted = context.marilin.textMuted;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'A cobrar',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: muted,
            ),
          ),
          // What is left once the credit in the customer's favor is
          // consumed (S2, S9).
          Text(
            formatMoney(draft.amountDue),
            style: TextStyle(
              fontSize: 40,
              fontWeight: FontWeight.w900,
              color: tokens.primary,
              fontFeatures: tokens.tabularStyle.fontFeatures,
            ),
          ),
          // The units taken from the customer's units in favor (S13).
          for (final line in draft.lines)
            if (line.prepaidQuantity > 0)
              _CreditLine(
                icon: Icons.inventory_2_outlined,
                text: unitsInFavorAppliedText(line),
                color: tokens.primary,
              ),
          for (final owed in unitsOwedTexts(draft))
            _CreditLine(icon: Icons.inventory_2_outlined, text: owed),
          if (draft.creditApplied > 0) ...[
            _CreditLine(
              icon: Icons.receipt_long_rounded,
              text: 'Total de la venta ${formatMoney(draft.total)}',
            ),
            _CreditLine(
              icon: Icons.savings_outlined,
              text:
                  'Saldo a favor aplicado ${formatMoney(-draft.creditApplied)}',
              color: tokens.primary,
            ),
            if (draft.amountDue == 0)
              _CreditLine(
                icon: Icons.check_circle_outline,
                text: 'Se paga con saldo a favor',
                color: tokens.primary,
              ),
          ],
          // The account before this sale, as context for the money received.
          if (balance != 0)
            Row(
              children: [
                Icon(Icons.history_rounded, size: 16, color: muted),
                const SizedBox(width: 6),
                Text(
                  balance > 0
                      ? 'Debe ${formatMoney(balance)} de antes'
                      : 'Saldo a favor ${formatMoney(-balance)}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: muted,
                    fontFeatures: tokens.tabularStyle.fontFeatures,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// What a rental delivery hands over: every unit from the customer's units
/// in favor, nothing to collect (S1).
class _RentalDeliveryBlock extends StatelessWidget {
  const _RentalDeliveryBlock({required this.draft});

  final SaleDraftState draft;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<SalesTokens>()!;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CreditLine(
            icon: Icons.check_circle_outline,
            text: 'Se entregan con las unidades a favor, sin cobro',
            color: tokens.primary,
          ),
          for (final line in draft.lines)
            _CreditLine(
              icon: Icons.inventory_2_outlined,
              text: unitsInFavorAppliedText(line),
            ),
          for (final owed in unitsOwedTexts(draft))
            _CreditLine(icon: Icons.inventory_2_outlined, text: owed),
        ],
      ),
    );
  }
}

/// One line under the amount to collect that explains it.
class _CreditLine extends StatelessWidget {
  const _CreditLine({required this.icon, required this.text, this.color});

  final IconData icon;
  final String text;

  /// The muted text color when null.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<SalesTokens>()!;
    final color = this.color ?? context.marilin.textMuted;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: color,
                fontFeatures: tokens.tabularStyle.fontFeatures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── "Monto recibido" for cash and transfer (S2) ──────────────────────────────

/// What the customer hands over: below the amount due the rest stays as
/// debt, above it the rest pays previous debt and then stays as credit. A
/// customer who owes sees the debt and can collect all of it (S6). Hidden
/// when the credit in the customer's favor covers the whole sale.
class _CollectedAmountSection extends ConsumerWidget {
  const _CollectedAmountSection({required this.draft, required this.balance});

  final SaleDraftState draft;

  /// The customer account before this sale; negative is credit.
  final int balance;

  String? get _error =>
      draft.collectedAmount <= 0 ? 'Ingresá un monto mayor a \$0' : null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final method = draft.paymentMethod;
    final collects =
        method == PaymentMethod.cash || method == PaymentMethod.transfer;
    // By QR the transfer charges exactly the amount due (S10).
    if (!collects || draft.amountDue == 0 || draft.chargesTransferByQr) {
      return const SizedBox.shrink();
    }
    final owed = balance > 0 ? balance : 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: CollectedAmountField(
        // A new method or amount due starts again at the amount due.
        key: ValueKey((method, draft.amountDue)),
        initialAmount: draft.collectedAmount,
        unpaid: draft.unpaidAmount,
        errorText: _error,
        owedDebt: owed,
        payoffAmount: draft.amountDue + owed,
        onChanged: ref.read(saleDraftProvider.notifier).setCollectedAmount,
      ),
    );
  }
}

// ─── "Fecha de la transferencia" (S1, #15) ────────────────────────────────────

/// The day the transfer part was made or notified, set to today; only with
/// [transferDateEnabledProvider] on and a transfer or mixed payment recorded
/// by hand: a transfer by QR gets its day from Mercado Pago.
class _TransferDateSection extends ConsumerWidget {
  const _TransferDateSection({required this.draft});

  final SaleDraftState draft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final method = draft.paymentMethod;
    final hasTransfer =
        method == PaymentMethod.transfer || method == PaymentMethod.mixed;
    if (!ref.watch(transferDateEnabledProvider) ||
        !hasTransfer ||
        draft.chargesTransferByQr) {
      return const SizedBox.shrink();
    }
    final today = ref.watch(clockProvider)();
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      child: TransferDateField(
        value: draft.transferDate ?? TransferDate.dayOf(today),
        today: today,
        onChanged: ref.read(saleDraftProvider.notifier).setTransferDate,
      ),
    );
  }
}

// ─── "Cobrar la transferencia con QR de Mercado Pago" (S2, S3, S4) ──────────

/// The driver's choice to charge the transfer part with a Mercado Pago QR
/// instead of recording it by hand; only for a transfer or mixed payment.
/// On, it says what the QR charges, which stays as debt until it is paid.
class _QrTransferSection extends StatelessWidget {
  const _QrTransferSection({required this.draft, required this.onChanged});

  final SaleDraftState draft;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final method = draft.paymentMethod;
    if (method != PaymentMethod.transfer && method != PaymentMethod.mixed) {
      return const SizedBox.shrink();
    }
    final on = draft.chargesTransferByQr;
    final amount = draft.qrAmount;
    final String? note;
    if (!on) {
      note = null;
    } else if (amount > 0) {
      note = 'Por QR: ${formatMoney(amount)}. Queda fiado hasta que pague.';
    } else if (draft.qrCashPart > 0) {
      note = 'El efectivo cubre la venta: no queda nada para el QR.';
    } else {
      note = 'No queda nada para cobrar por QR.';
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SwitchListTile(
        key: SaleStep3Screen.chargeTransferByQrKey,
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(Icons.qr_code_2_rounded),
        title: const Text('Cobrar la transferencia con QR de Mercado Pago'),
        subtitle: note == null
            ? null
            : Text(
                note,
                style: amount > 0
                    ? null
                    : TextStyle(color: context.marilin.destructive),
              ),
        value: on,
        onChanged: onChanged,
      ),
    );
  }
}

// ─── Client + order summary card ──────────────────────────────────────────────

/// "2 Bidón 20L a favor": the units a line takes from the customer's units
/// in favor, not charged.
String unitsInFavorAppliedText(SaleItem line) =>
    '${line.prepaidQuantity} ${line.product.name} a favor';

/// "Debe 3 bidones": one per product the sale leaves below zero, when a
/// rental line takes more than the customer holds in favor (S6 D5).
List<String> unitsOwedTexts(SaleDraftState draft) => [
  for (final units in draft.unitsInFavorAfter.values)
    if (units < 0) bidonesPhrase(units)!,
];

class SaleStep3ClientCard extends StatelessWidget {
  const SaleStep3ClientCard({
    super.key,
    required this.draft,
    this.onUseUnitsInFavorChanged,
    this.isRentalDelivery = false,
  });

  final SaleDraftState draft;

  /// Every unit comes from the units in favor (S1): each line shows
  /// "a favor" instead of a $0 price.
  final bool isRentalDelivery;

  /// Turns the customer's units in favor on or off for this sale; the
  /// switch shows only when a line could take them and this is set.
  final ValueChanged<bool>? onUseUnitsInFavorChanged;

  static const useUnitsInFavorKey = Key('sale-step3-use-units-in-favor');

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<SalesTokens>()!;
    final onToggle = onUseUnitsInFavorChanged;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.marilin.fill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.marilin.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ...draft.lines.map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  ProductGlyphIcon(
                    ProductGlyph.resolve(
                      code: item.product.containerType,
                      label: item.product.name,
                    ),
                    size: 14,
                    color: context.marilin.textMuted,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      item.prepaidQuantity > 0 && !isRentalDelivery
                          ? '${item.quantity}× ${item.product.name} '
                                '(${item.prepaidQuantity} a favor)'
                          : '${item.quantity}× ${item.product.name}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  Text(
                    isRentalDelivery ? 'a favor' : formatMoney(item.subtotal),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFeatures: tokens.tabularStyle.fontFeatures,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (onToggle != null && draft.hasUnitsInFavorToApply)
            SwitchListTile(
              key: useUnitsInFavorKey,
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Usar unidades a favor'),
              subtitle: Text(
                draft.useUnitsInFavor
                    ? 'Se entregan sin cobrar'
                    : 'Se cobran todas las unidades',
              ),
              value: draft.useUnitsInFavor,
              onChanged: onToggle,
            ),
        ],
      ),
    );
  }
}

// ─── 2×2 Payment grid ─────────────────────────────────────────────────────────

class _PaymentGrid extends ConsumerWidget {
  const _PaymentGrid({required this.draft});

  final SaleDraftState draft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GridView(
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        mainAxisExtent: 80,
      ),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      // Iterate gridMethods (cash, transfer, mixed, credit) — route excluded
      children: PaymentMethod.gridMethods.map((method) {
        final isSelected = draft.paymentMethod == method;
        return _PaymentCard(
          method: method,
          selected: isSelected,
          onTap: () =>
              ref.read(saleDraftProvider.notifier).setPaymentMethod(method),
        );
      }).toList(),
    );
  }
}

class _PaymentCard extends StatelessWidget {
  const _PaymentCard({
    required this.method,
    required this.selected,
    required this.onTap,
  });

  final PaymentMethod method;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).extension<SalesTokens>()!.primary;
    final foreground = selected ? Colors.white : context.marilin.ink;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: selected
          ? BorderSide.none
          : BorderSide(color: context.marilin.border),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: method.label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected ? primary : context.marilin.surface,
        shape: shape,
        child: InkWell(
          onTap: onTap,
          customBorder: shape,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(paymentMethodIcon(method), size: 26, color: foreground),
                const SizedBox(height: 4),
                Text(
                  method.label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: foreground,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Progressive-disclosure mixed amounts (AnimatedSize ~200ms easeOut) ───────

class _MixedAmountsSection extends ConsumerStatefulWidget {
  const _MixedAmountsSection({required this.draft, required this.balance});

  final SaleDraftState draft;

  /// The customer account before this sale; negative is credit.
  final int balance;

  @override
  ConsumerState<_MixedAmountsSection> createState() =>
      _MixedAmountsSectionState();
}

class _MixedAmountsSectionState extends ConsumerState<_MixedAmountsSection> {
  final _cashController = TextEditingController();
  final _transferController = TextEditingController();

  @override
  void dispose() {
    _cashController.dispose();
    _transferController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_MixedAmountsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    // When method changes away from mixed, clear the text fields
    if (oldWidget.draft.paymentMethod == PaymentMethod.mixed &&
        widget.draft.paymentMethod != PaymentMethod.mixed) {
      _cashController.clear();
      _transferController.clear();
    }
  }

  void _onCashChanged(String value) {
    final cash = AmountField.parseAmount(value);
    final transfer = AmountField.parseAmount(_transferController.text);
    ref
        .read(saleDraftProvider.notifier)
        .setMixedAmounts(cash: cash, transfer: transfer);
  }

  void _onTransferChanged(String value) {
    final cash = AmountField.parseAmount(_cashController.text);
    final transfer = AmountField.parseAmount(value);
    ref
        .read(saleDraftProvider.notifier)
        .setMixedAmounts(cash: cash, transfer: transfer);
  }

  /// Fills one field with the whole amount due.
  void _fillAll({required bool cash}) {
    final total = widget.draft.amountDue;
    final text = editableAmount(total);
    _cashController.text = cash ? text : '0';
    _transferController.text = cash ? '0' : text;
    ref
        .read(saleDraftProvider.notifier)
        .setMixedAmounts(cash: cash ? total : 0, transfer: cash ? 0 : total);
  }

  @override
  Widget build(BuildContext context) {
    final isMixed = widget.draft.paymentMethod == PaymentMethod.mixed;
    // By QR only the cash part is typed: the QR charges the rest (S10).
    final byQr = widget.draft.chargesTransferByQr;
    final primary = Theme.of(context).extension<SalesTokens>()!.primary;

    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      child: isMixed
          ? Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SectionLabel('MONTOS MIXTOS'),
                  // What beyond the sale pays (S6).
                  if (widget.balance > 0) OwedDebtNote(owed: widget.balance),
                  const SizedBox(height: 10),
                  if (!byQr) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ActionChip(
                          label: const Text('Todo en efectivo'),
                          onPressed: () => _fillAll(cash: true),
                        ),
                        ActionChip(
                          label: const Text('Todo por transferencia'),
                          onPressed: () => _fillAll(cash: false),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  AmountField(
                    focusColor: primary,
                    label: 'Efectivo',
                    controller: _cashController,
                    onChanged: _onCashChanged,
                  ),
                  if (!byQr) ...[
                    const SizedBox(height: 10),
                    AmountField(
                      focusColor: primary,
                      label: 'Transferencia',
                      controller: _transferController,
                      onChanged: _onTransferChanged,
                    ),
                  ],
                  const SizedBox(height: 12),
                ],
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}

// ─── Live "Falta: $X" indicator ───────────────────────────────────────────────

class _RemainingIndicator extends StatelessWidget {
  const _RemainingIndicator({required this.draft, required this.balance});

  final SaleDraftState draft;

  /// The customer account before this sale; negative is credit.
  final int balance;

  @override
  Widget build(BuildContext context) {
    // Below the amount due the rest stays as debt (S2), added to the
    // previous one (S11).
    if (draft.isPartialPayment) {
      return UnpaidAmountNote(
        unpaid: draft.unpaidAmount,
        previousDebt: balance > 0 ? balance : 0,
      );
    }
    final tokens = Theme.of(context).extension<SalesTokens>()!;
    final remaining = draft.remaining;
    // Beyond the total is covered too: the rest pays previous debt.
    final isCovered = remaining <= 0;

    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Row(
        children: [
          Icon(
            isCovered ? Icons.check_circle_outline : Icons.error_outline,
            size: 16,
            color: isCovered ? tokens.primary : tokens.destructive,
          ),
          const SizedBox(width: 6),
          Text(
            isCovered ? 'Cubierto' : 'Falta: ${formatMoney(remaining)}',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: isCovered ? tokens.primary : tokens.destructive,
              fontFeatures: tokens.tabularStyle.fontFeatures,
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Section label ────────────────────────────────────────────────────────────

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w800,
        color: context.marilin.ink,
      ),
    );
  }
}

// ─── Footer with "Confirmar" button ──────────────────────────────────────────

class _Footer extends ConsumerStatefulWidget {
  const _Footer({
    required this.draft,
    required this.balance,
    required this.isRentalDelivery,
  });

  final SaleDraftState draft;

  /// The customer account before this sale; negative is credit.
  final int balance;

  /// Confirming records a rental delivery: no payment method, nothing
  /// collected (S1).
  final bool isRentalDelivery;

  @override
  ConsumerState<_Footer> createState() => _FooterState();
}

class _FooterState extends ConsumerState<_Footer> {
  /// A confirmation is in progress: from the first tap to the save.
  bool _busy = false;

  /// The draft is being saved: the button shows the spinner.
  bool _saving = false;

  SaleDraftState get draft => widget.draft;

  bool get _isRentalDelivery => widget.isRentalDelivery;

  bool get _canConfirm =>
      _isRentalDelivery ? draft.canProceedToStep3 : draft.canConfirm;

  /// "Confirmar" (or "Registrar entrega"): locked from the first tap, before
  /// any question, so a fast second tap can neither ask twice nor record
  /// twice (S10). Unlocked again when the driver backs out of a question or
  /// the save fails; a saved draft leaves the screen.
  Future<void> _confirm(
    List<CustomerContainerBalance> balances,
    List<ContainerType> containerTypes,
    Set<String> lockedTypes,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    var saved = false;
    try {
      saved = await _askAndCommit(balances, containerTypes, lockedTypes);
    } finally {
      if (!saved && mounted) {
        setState(() {
          _busy = false;
          _saving = false;
        });
      }
    }
  }

  /// Asks what the draft needs (money left as credit, a partial payment,
  /// the containers returned) and saves it. True once saved and the screen
  /// is left; false when the driver backs out or the save fails. The types
  /// in [lockedTypes] (the dispenser of the customer's active rental) are
  /// never taken back here (S12 b).
  ///
  /// The returns are asked whenever the customer holds a container that can
  /// come back: every type with custody, delivered in this sale or not, each
  /// from 0 (S3-S5). Skeletons are not listed: their section counts them.
  Future<bool> _askAndCommit(
    List<CustomerContainerBalance> balances,
    List<ContainerType> containerTypes,
    Set<String> lockedTypes,
  ) async {
    // Read now: the draft starts over once saved.
    final isRentalDelivery = _isRentalDelivery;
    final draft = this.draft;
    final notifier = ref.read(saleDraftProvider.notifier);
    // The transfer part goes by Mercado Pago QR (S4, S10): the driver
    // already chose to leave it as debt until it is paid, so no question
    // about money left as debt or credit is asked.
    final byQr = !isRentalDelivery && draft.chargesTransferByQr;
    // S6: money beyond the sale and the whole debt asks first, it may be a
    // typing error; correcting stays here and saves nothing.
    final breakdown = draft.receivedBreakdown(widget.balance);
    if (!isRentalDelivery && !byQr && breakdown.credit > 0) {
      final owed = widget.balance > 0 ? widget.balance : 0;
      final keep = await confirmLeavingCredit(
        context,
        received: breakdown.received,
        covered: draft.amountDue + owed,
        hasDebt: owed > 0,
        credit: -breakdown.balanceAfter,
      );
      if (!keep || !mounted) return false;
    }
    // S4: a partial sale asks first; cancelling stays on this step and
    // saves nothing.
    if (!isRentalDelivery && !byQr && draft.isPartialPayment) {
      final confirmed = await confirmPartialPayment(
        context,
        draft.unpaidAmount,
        previousDebt: widget.balance > 0 ? widget.balance : 0,
      );
      if (!confirmed || !mounted) return false;
    }
    // Fiado collects nothing: a wrong tap on it would grow the debt
    // unnoticed, so it asks first (field-test-6 S1).
    if (!isRentalDelivery &&
        !byQr &&
        draft.paymentMethod == PaymentMethod.credit &&
        draft.amountDue > 0) {
      final confirmed = await confirmCreditSale(
        context,
        amount: draft.amountDue,
        customerName: draft.customer?.name ?? 'el cliente',
        previousDebt: widget.balance > 0 ? widget.balance : 0,
      );
      if (!confirmed || !mounted) return false;
    }
    final custody = custodyByContainerType(balances);
    // The rental's dispenser (Frío y Calor) is not offered: it only comes
    // back with the rental ending, never with a sale (S6).
    final returnable = [
      for (final type in containerTypes)
        if (type.code != ContainerType.skeletonCode &&
            !lockedTypes.contains(type.code) &&
            (custody[type.code] ?? 0) > 0)
          type,
    ];
    final visitId = draft.visitId;

    // Holding only the rental's dispenser, nothing can come back here.
    if (returnable.isNotEmpty) {
      final returns = await showDialog<Map<String, int>>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => ContainerReturnDialog(
          containerTypes: returnable,
          custody: custody,
          lockedTypes: lockedTypes,
          title: 'Retorno de Envases',
          message:
              'Cargá los envases vacíos que devuelve el cliente. '
              '${isRentalDelivery ? 'Se registran con esta entrega.' : 'Se registran con esta venta.'}',
          confirmLabel: 'Confirmar',
          onConfirm: (returns) => Navigator.of(dialogContext).pop(returns),
        ),
      );
      // Closed without confirming: nothing is saved.
      if (returns == null || !mounted) return false;
      notifier.setReturnedContainers(returns);
    } else {
      notifier.setReturnedContainers(const {});
    }

    setState(() => _saving = true);
    final String? saleId;
    try {
      saleId = await notifier.commit();
    } catch (e) {
      if (mounted) {
        TopToast.showError(
          context,
          failureMessage(
            e,
            fallback: isRentalDelivery
                ? 'No se guardó la entrega. Reintentá.'
                : 'No se guardó la venta. Reintentá.',
          ),
        );
      }
      return false;
    }
    if (visitId != null) ref.invalidate(visitMovementsProvider(visitId));
    if (!mounted) return true;
    final navigator = Navigator.of(context);
    if (visitId != null) {
      navigator.pop();
      navigator.pop();
    } else {
      navigator.popUntil((route) => route.isFirst);
      // The success toast only for sales outside a visit.
      TopToast.showSuccess(
        context,
        isRentalDelivery ? 'Entrega registrada' : 'Venta registrada con éxito',
      );
    }
    // The sale is saved with the QR part as debt: now the link is asked
    // for it, on top of where the sale went back to (S4). This screen is
    // gone, so the route outlives it.
    final customer = draft.customer;
    if (byQr && saleId != null && customer != null) {
      unawaited(
        navigator.push(
          PaymentLinkScreen.route(
            request: PaymentLinkRequest.sale(
              customerId: customer.id,
              saleId: saleId,
              amount: draft.qrAmount,
            ),
            customerName: customer.name,
          ),
        ),
      );
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<SalesTokens>()!;
    return Container(
      decoration: BoxDecoration(
        color: context.marilin.surface,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.07),
            blurRadius: 12,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Where the money beyond the sale goes, right before confirming
          // it (S2).
          if (!_isRentalDelivery && draft.extraReceived > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: ReceivedBreakdownNote(
                  breakdown: draft.receivedBreakdown(widget.balance),
                ),
              ),
            ),
          Row(
            children: [
              // Botón Atrás
              Expanded(
                flex: 4,
                child: OutlinedButton(
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.primary,
                    side: BorderSide(
                      color: Theme.of(context).colorScheme.primary,
                      width: 1.5,
                    ),
                    minimumSize: const Size(0, 56),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'Atrás',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              // Botón Confirmar — gated by canConfirm (REQ-COB-06)
              Expanded(
                flex: 6,
                child: Consumer(
                  builder: (context, ref, child) {
                    final balancesAsync = ref.watch(
                      customerContainerBalancesProvider(
                        draft.customer?.id ?? '',
                      ),
                    );
                    final containerTypes = ref
                        .watch(containerTypesProvider)
                        .maybeWhen(
                          data: (types) => types,
                          orElse: () => <ContainerType>[],
                        );
                    final lockedTypes =
                        ref
                            .watch(
                              customerLentContainerTypesProvider(
                                draft.customer?.id ?? '',
                              ),
                            )
                            .value ??
                        const <String>{};

                    return FilledButton(
                      onPressed: _canConfirm && !_busy
                          ? () => _confirm(
                              balancesAsync.maybeWhen(
                                data: (list) => list,
                                orElse: () => <CustomerContainerBalance>[],
                              ),
                              containerTypes,
                              lockedTypes,
                            )
                          : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: tokens.primary,
                        disabledBackgroundColor: context.marilin.border,
                        minimumSize: const Size(0, 56),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              // Nothing is sold: the units in favor are
                              // handed over (S10).
                              _isRentalDelivery
                                  ? 'Registrar entrega'
                                  : 'Confirmar',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
