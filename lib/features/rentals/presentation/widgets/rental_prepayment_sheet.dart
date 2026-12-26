import 'package:flutter/material.dart';

import 'package:app/core/presentation/failure_message.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/payments/domain/transfer_date.dart';
import 'package:app/features/payments/presentation/widgets/transfer_date_field.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/rentals/domain/rental_due_dates.dart';
import 'package:app/features/rentals/domain/rental_prepayment_rules.dart';
import 'package:app/features/rentals/presentation/widgets/mixed_amount_fields.dart';
import 'package:app/features/rentals/presentation/widgets/quantity_stepper.dart';

/// What the driver chose to prepay a rental with: a mixed one carries its
/// [cashAmount] and [transferAmount] (field test 8, S4), a single method
/// none.
typedef RentalPrepaymentRequest = ({
  int periods,
  int amount,
  RentalPrepaymentMethod method,
  int? cashAmount,
  int? transferAmount,
  DateTime? transferDate,
});

/// Opens the [RentalPrepaymentSheet]. It closes with the request once
/// [onSubmit] saved it, or with null when the driver closes it.
Future<RentalPrepaymentRequest?> showRentalPrepaymentSheet(
  BuildContext context, {
  required int periodFee,
  required DateTime today,
  required bool showTransferDate,
  required RentalDueDates Function(int periods) coverageFor,
  required Future<void> Function(RentalPrepaymentRequest request) onSubmit,
}) => showModalBottomSheet<RentalPrepaymentRequest>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => RentalPrepaymentSheet(
    periodFee: periodFee,
    today: today,
    showTransferDate: showTransferDate,
    coverageFor: coverageFor,
    onSubmit: onSubmit,
  ),
);

/// "Adelantar cuotas" (S6, #7; field test 8, S4 and S5), the same on the
/// profile and the visit, in this order: the rental's current fee
/// ([periodFee], locked, D3), how many whole periods (1..12, D7), what they
/// leave paid ([coverageFor]), the total, the method (Efectivo,
/// Transferencia or Mixto with both parts adding up to the total) with the
/// transfer date (S1, #15) when [showTransferDate] (the TRANSFER_DATE
/// flag), and "Confirmar adelanto".
///
/// It submits itself through [onSubmit]: while saving the CTA shows
/// progress and ignores more taps; a failure stays inline with a retry and
/// the sheet open; a success pops the request. A dumb widget.
class RentalPrepaymentSheet extends StatefulWidget {
  const RentalPrepaymentSheet({
    super.key,
    required this.periodFee,
    required this.today,
    required this.showTransferDate,
    required this.coverageFor,
    required this.onSubmit,
  });

  final int periodFee;
  final DateTime today;
  final bool showTransferDate;

  /// Up to when the rental is paid with that many more periods.
  final RentalDueDates Function(int periods) coverageFor;
  final Future<void> Function(RentalPrepaymentRequest request) onSubmit;

  static const title = 'Adelantar cuotas';
  static const note = 'Queda a cuenta del alquiler, no como saldo a favor.';
  static const failureFallback = 'No se pudo adelantar. Reintentá.';
  static const mixedCovered = 'Suma el total del adelanto.';

  static const confirmKey = Key('rental-prepayment-confirm');
  static const periodsCountKey = Key('rental-prepayment-periods');
  static const periodsFewerKey = Key('rental-prepayment-periods-fewer');
  static const periodsMoreKey = Key('rental-prepayment-periods-more');
  static const coverageKey = Key('rental-prepayment-coverage');
  static const cashKey = Key('rental-prepayment-cash');
  static const transferKey = Key('rental-prepayment-transfer');
  static const mixedStatusKey = Key('rental-prepayment-mixed-status');
  static const errorKey = Key('rental-prepayment-error');
  static const retryKey = Key('rental-prepayment-retry');
  static Key methodKey(RentalPrepaymentMethod method) =>
      ValueKey('rental-prepayment-method-${method.name}');

  /// What the line under the Mixto parts says, and whether it blocks the
  /// CTA: a missing part, parts short of or over the [total], or covered.
  static ({String text, bool ok}) mixedStatus(
    int total,
    int cash,
    int transfer,
  ) {
    if (cash <= 0 || transfer <= 0) {
      return (text: RentalPrepaymentRules.mixedPartsRequired, ok: false);
    }
    final rest = total - cash - transfer;
    if (rest == 0) return (text: mixedCovered, ok: true);
    final gap = rest > 0
        ? 'Faltan ${formatMoney(rest)}.'
        : 'Sobran ${formatMoney(-rest)}.';
    return (text: '${RentalPrepaymentRules.mixedMismatch} $gap', ok: false);
  }

  @override
  State<RentalPrepaymentSheet> createState() => _RentalPrepaymentSheetState();
}

class _RentalPrepaymentSheetState extends State<RentalPrepaymentSheet> {
  int _periods = RentalPrepaymentRules.minPeriods;
  RentalPrepaymentMethod _method = RentalPrepaymentMethod.cash;
  late DateTime _transferDate = TransferDate.dayOf(widget.today);
  final _cash = TextEditingController();
  final _transfer = TextEditingController();
  bool _saving = false;
  String? _error;

  int get _total => RentalPrepaymentRules.amountFor(_periods, widget.periodFee);

  bool get _mixed => _method == RentalPrepaymentMethod.mixed;

  bool get _withDate =>
      widget.showTransferDate && _method != RentalPrepaymentMethod.cash;

  ({String text, bool ok}) get _mixedStatus =>
      RentalPrepaymentSheet.mixedStatus(
        _total,
        MixedAmountFields.partOf(_cash),
        MixedAmountFields.partOf(_transfer),
      );

  bool get _canConfirm => !_mixed || _mixedStatus.ok;

  @override
  void dispose() {
    _cash.dispose();
    _transfer.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    // A tap while saving submits nothing else.
    if (_saving || !_canConfirm) return;
    final RentalPrepaymentRequest request = (
      periods: _periods,
      amount: _total,
      method: _method,
      cashAmount: _mixed ? MixedAmountFields.partOf(_cash) : null,
      transferAmount: _mixed ? MixedAmountFields.partOf(_transfer) : null,
      transferDate: _withDate ? _transferDate : null,
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSubmit(request);
      if (!mounted) return;
      Navigator.of(context).pop(request);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = failureMessage(
          e,
          fallback: RentalPrepaymentSheet.failureFallback,
        );
      });
    }
  }

  void _edit(VoidCallback change) => setState(() {
    change();
    _error = null;
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final tokens = context.marilin;
    return PopScope(
      canPop: !_saving,
      child: SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            24,
            0,
            24,
            24 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                RentalPrepaymentSheet.title,
                style: textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: tokens.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Cuota ${formatMoney(widget.periodFee)}',
                style: textTheme.bodyMedium?.copyWith(
                  color: tokens.inkSecondary,
                ),
              ),
              const SizedBox(height: 20),
              AbsorbPointer(
                absorbing: _saving,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _PeriodsRow(
                      periods: _periods,
                      onChanged: (v) => _edit(() => _periods = v),
                    ),
                    const SizedBox(height: 12),
                    _CoverageCard(dueDates: widget.coverageFor(_periods)),
                    const SizedBox(height: 16),
                    Text(
                      'Total ${formatMoney(_total)}',
                      style: textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: tokens.ink,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text('Forma de pago', style: textTheme.labelLarge),
                    const SizedBox(height: 8),
                    SegmentedButton<RentalPrepaymentMethod>(
                      showSelectedIcon: false,
                      style: SegmentedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                      ),
                      segments: [
                        for (final m in RentalPrepaymentMethod.values)
                          ButtonSegment(
                            value: m,
                            label: Text(
                              m.label,
                              key: RentalPrepaymentSheet.methodKey(m),
                            ),
                          ),
                      ],
                      selected: {_method},
                      onSelectionChanged: (s) => _edit(() {
                        _method = s.single;
                        _cash.clear();
                        _transfer.clear();
                      }),
                    ),
                    if (_mixed) ...[
                      const SizedBox(height: 12),
                      MixedAmountFields(
                        cash: _cash,
                        transfer: _transfer,
                        cashKey: RentalPrepaymentSheet.cashKey,
                        transferKey: RentalPrepaymentSheet.transferKey,
                        statusKey: RentalPrepaymentSheet.mixedStatusKey,
                        status: _mixedStatus.text,
                        statusTone: _mixedStatus.ok
                            ? MixedAmountStatusTone.success
                            : MixedAmountStatusTone.error,
                        onChanged: () => _edit(() {}),
                      ),
                    ],
                    if (_withDate) ...[
                      const SizedBox(height: 12),
                      TransferDateField(
                        value: _transferDate,
                        today: widget.today,
                        onChanged: (d) => _edit(() => _transferDate = d),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: tokens.textMuted,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      RentalPrepaymentSheet.note,
                      style: textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
              if (_error case final error?) ...[
                const SizedBox(height: 12),
                _ErrorBanner(message: error, onRetry: _confirm),
              ],
              const SizedBox(height: 16),
              SizedBox(
                height: 56,
                child: FilledButton(
                  key: RentalPrepaymentSheet.confirmKey,
                  onPressed: _canConfirm ? _confirm : null,
                  child: _saving
                      ? SizedBox.square(
                          dimension: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Theme.of(context).colorScheme.onPrimary,
                          ),
                        )
                      : const Text('Confirmar adelanto'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Cuotas a adelantar" with its −/+ stepper.
class _PeriodsRow extends StatelessWidget {
  const _PeriodsRow({required this.periods, required this.onChanged});

  final int periods;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          'Cuotas a adelantar',
          style: Theme.of(context).textTheme.titleSmall,
        ),
      ),
      QuantityStepper(
        value: periods,
        min: RentalPrepaymentRules.minPeriods,
        max: RentalPrepaymentRules.maxPeriods,
        onChanged: onChanged,
        countKey: RentalPrepaymentSheet.periodsCountKey,
        fewerKey: RentalPrepaymentSheet.periodsFewerKey,
        moreKey: RentalPrepaymentSheet.periodsMoreKey,
      ),
    ],
  );
}

/// "Pagado hasta dd/MM · Próximo vencimiento dd/MM" the chosen periods
/// leave, on a tonal container.
class _CoverageCard extends StatelessWidget {
  const _CoverageCard({required this.dueDates});

  final RentalDueDates dueDates;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = [?dueDates.paidUntilText, ?dueDates.nextDueText].join(' · ');
    return Container(
      key: RentalPrepaymentSheet.coverageKey,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(
            Icons.event_available_rounded,
            size: 20,
            color: scheme.onSecondaryContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: scheme.onSecondaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The failure of the last submit, with "Reintentar", on the M3 error
/// container.
class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: RentalPrepaymentSheet.errorKey,
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 20,
            color: scheme.onErrorContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: scheme.onErrorContainer),
            ),
          ),
          TextButton(
            key: RentalPrepaymentSheet.retryKey,
            onPressed: onRetry,
            style: TextButton.styleFrom(
              foregroundColor: scheme.onErrorContainer,
            ),
            child: const Text('Reintentar'),
          ),
        ],
      ),
    );
  }
}
