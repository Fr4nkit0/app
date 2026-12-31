import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/presentation/failure_message.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/rentals/domain/rental_due_dates.dart';
import 'package:app/features/rentals/domain/rental_prepayment_rules.dart';
import 'package:app/features/rentals/presentation/providers/rental_prepayment_providers.dart';
import 'package:app/features/rentals/presentation/widgets/rental_prepayment_panel.dart';
import 'package:app/features/rentals/presentation/widgets/rental_prepayment_sheet.dart';

/// The prepayments of [rental] on the customer profile and the visit (S6,
/// #7), only with RENTAL_PREPAYMENTS: "Pagado hasta" (optimistic for the
/// prepayments not pushed yet), "Adelantar cuotas" and "Anular". Nothing
/// with the flag off.
///
/// A prepayment made here is linked to the visit [visitId] resolves to
/// (the stop being visited, or the customer's visit of today from the
/// profile); [canPrepay] false (a closed visit, a rental without a charge
/// day or a fee) hides the action.
class RentalPrepaymentSection extends ConsumerWidget {
  const RentalPrepaymentSection({
    super.key,
    required this.rental,
    required this.visitId,
    this.canPrepay = true,
  });

  final CustomerRental rental;
  final Future<String?> Function() visitId;
  final bool canPrepay;

  /// Opens the sheet, which submits through the use case and stays open
  /// with the error on a failure; the success toast shows once it closed.
  /// The coverage the sheet shows counts the [unpushed] periods the server
  /// does not hold yet plus the chosen ones.
  Future<void> _prepay(
    BuildContext context,
    WidgetRef ref, {
    required int fee,
    required int unpushed,
  }) async {
    final done = await showRentalPrepaymentSheet(
      context,
      periodFee: fee,
      today: ref.read(clockProvider)(),
      showTransferDate: ref.read(transferDateEnabledProvider),
      coverageFor: (periods) =>
          RentalDueDates.of(rental, unpushedPeriods: unpushed + periods),
      onSubmit: (request) async {
        final visit = await visitId();
        await ref
            .read(registerRentalPrepaymentUseCaseProvider)
            .execute(
              rentalId: rental.id,
              periods: request.periods,
              method: request.method,
              amount: request.amount,
              cashAmount: request.cashAmount,
              transferAmount: request.transferAmount,
              transferDate: request.transferDate,
              visitId: visit,
            );
      },
    );
    if (done == null || !context.mounted) return;
    TopToast.showSuccess(
      context,
      done.periods == 1
          ? 'Cuota adelantada'
          : '${done.periods} cuotas adelantadas',
    );
  }

  Future<void> _cancel(
    BuildContext context,
    WidgetRef ref,
    RentalPrepayment prepayment,
  ) async {
    final reason = await showCancelRentalPrepaymentDialog(context);
    if (reason == null || !context.mounted) return;
    try {
      await ref
          .read(cancelRentalPrepaymentUseCaseProvider)
          .execute(prepayment.id, reason: reason);
      if (!context.mounted) return;
      TopToast.showSuccess(context, 'Adelanto anulado');
    } catch (e) {
      if (!context.mounted) return;
      TopToast.showError(
        context,
        failureMessage(e, fallback: 'No se pudo anular. Reintentá.'),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(rentalPrepaymentsEnabledProvider)) {
      return const SizedBox.shrink();
    }
    final prepayments =
        ref.watch(rentalPrepaymentsProvider(rental.id)).value ??
        const <RentalPrepayment>[];
    final unpushed = prepayments
        .where((p) => !p.pushed && p.status == RentalPrepaymentStatus.active)
        .fold<int>(0, (sum, p) => sum + p.periods);
    final fee = RentalPrepaymentRules.periodFeeOf(rental);
    final prepayable = canPrepay && rental.hasChargeDate && fee != null;
    return RentalPrepaymentPanel(
      dueDates: RentalDueDates.of(rental, unpushedPeriods: unpushed),
      prepayments: prepayments,
      onPrepay: prepayable
          ? () => _prepay(context, ref, fee: fee, unpushed: unpushed)
          : null,
      onCancel: (p) => _cancel(context, ref, p),
    );
  }
}
