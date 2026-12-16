import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/providers/online_provider.dart';
import 'package:app/core/presentation/failure_message.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/payment_links/domain/payment_link_charge.dart';
import 'package:app/features/payment_links/presentation/payment_link_screen.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/payments/presentation/widgets/confirm_debt_payment.dart';
import 'package:app/features/payments/presentation/widgets/debt_payment_sheet.dart';

/// Opens [DebtPaymentSheet], asks to confirm the chosen split
/// ([confirmDebtPayment], S1), registers it and reports the outcome with a
/// toast. Does nothing when the sheet is dismissed or the payment is not
/// confirmed. With [transferDateEnabledProvider] on, a transfer also
/// records its day (S1, #15).
///
/// With [mercadoPagoLinksEnabledProvider] on and the device online, checked
/// once before the sheet opens, a transfer may also be charged with a
/// Mercado Pago QR (S2, S3): its transfer part skips the manual
/// confirmation and goes into a balance link ([PaymentLinkScreen]); the
/// cash part of a Mixto is confirmed and registered first, as always.
Future<void> registerDebtPayment(
  BuildContext context,
  WidgetRef ref, {
  required Customer customer,
  required int debt,
  String? visitId,
}) async {
  final transferDateEnabled = ref.read(transferDateEnabledProvider);
  final today = ref.read(clockProvider)();
  final mercadoPagoAvailable =
      ref.read(mercadoPagoLinksEnabledProvider) &&
      await ref.read(isOnlineProvider)();
  if (!context.mounted) return;
  final split = await showModalBottomSheet<PaymentSplit>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
      ),
      child: DebtPaymentSheet(
        totalDebt: debt,
        transferDateEnabled: transferDateEnabled,
        mercadoPagoAvailable: mercadoPagoAvailable,
        today: today,
      ),
    ),
  );
  if (split == null || !context.mounted) return;
  if (split is QrPaymentSplit) {
    return _chargeWithQr(
      context,
      ref,
      customer: customer,
      debt: debt,
      split: split,
      visitId: visitId,
    );
  }
  final confirmed = await confirmDebtPayment(
    context,
    split: split,
    remaining: debt - split.total,
  );
  if (!confirmed || !context.mounted) return;

  if (!await _register(context, ref, customer, split, visitId)) return;
  if (!context.mounted) return;
  _showRegistered(context);
}

/// Registers the cash part of [split] (asked and confirmed like any debt
/// payment) and then charges its transfer part with a Mercado Pago QR.
/// Nothing goes into the link when the cash part is not confirmed or not
/// saved.
Future<void> _chargeWithQr(
  BuildContext context,
  WidgetRef ref, {
  required Customer customer,
  required int debt,
  required QrPaymentSplit split,
  String? visitId,
}) async {
  final cash = PaymentSplit(cash: split.cash);
  if (cash.total > 0) {
    final confirmed = await confirmDebtPayment(
      context,
      split: cash,
      remaining: debt - cash.total,
    );
    if (!confirmed || !context.mounted) return;
    if (!await _register(context, ref, customer, cash, visitId)) return;
    if (!context.mounted) return;
  }
  final paid = await PaymentLinkScreen.open(
    context,
    request: PaymentLinkRequest.balance(
      customerId: customer.id,
      amount: split.transfer,
    ),
    customerName: customer.name,
  );
  if (!context.mounted) return;
  if (cash.total > 0 || paid) _showRegistered(context);
}

/// Registers [split]; on failure shows why and resolves to false.
Future<bool> _register(
  BuildContext context,
  WidgetRef ref,
  Customer customer,
  PaymentSplit split,
  String? visitId,
) async {
  try {
    await ref
        .read(registerDebtPaymentUseCaseProvider)
        .execute(customerId: customer.id, split: split, visitId: visitId);
    return true;
  } catch (e) {
    if (context.mounted) {
      TopToast.show(
        context,
        message: failureMessage(
          e,
          fallback: 'No se guardó el pago. Reintentá.',
        ),
        icon: Icons.error_outline,
        color: MarilinColors.destructive,
      );
    }
    return false;
  }
}

void _showRegistered(BuildContext context) {
  TopToast.show(
    context,
    message: 'Pago registrado con éxito',
    icon: Icons.check_circle_rounded,
    color: MarilinColors.success,
  );
}
