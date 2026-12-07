import 'package:flutter/material.dart';

import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/payments/domain/transfer_date.dart';
import 'package:app/features/payments/presentation/widgets/transfer_date_field.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/rentals/domain/rental_prepayment_rules.dart';
import 'package:app/features/rentals/presentation/widgets/quantity_stepper.dart';

/// What the driver chose to prepay a rental with.
typedef RentalPrepaymentChoice = ({
  int periods,
  int amount,
  RentalPrepaymentMethod method,
  DateTime? transferDate,
});

/// Opens the [RentalPrepaymentSheet]; null when the driver closes it.
Future<RentalPrepaymentChoice?> showRentalPrepaymentSheet(
  BuildContext context, {
  required int periodFee,
  required DateTime today,
  required bool showTransferDate,
}) => showModalBottomSheet<RentalPrepaymentChoice>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => RentalPrepaymentSheet(
    periodFee: periodFee,
    today: today,
    showTransferDate: showTransferDate,
  ),
);

/// "Adelantar cuotas" (S6, #7): how many whole periods (1..12, D7) at the
/// rental's current fee ([periodFee], locked, D3), the total, and the
/// method; a transfer carries its date (S1, #15) when [showTransferDate]
/// (the TRANSFER_DATE flag). A dumb widget: it pops the choice.
class RentalPrepaymentSheet extends StatefulWidget {
  const RentalPrepaymentSheet({
    super.key,
    required this.periodFee,
    required this.today,
    required this.showTransferDate,
  });

  final int periodFee;
  final DateTime today;
  final bool showTransferDate;

  static const title = 'Adelantar cuotas';
  static const confirmKey = Key('rental-prepayment-confirm');
  static const periodsCountKey = Key('rental-prepayment-periods');
  static const periodsFewerKey = Key('rental-prepayment-periods-fewer');
  static const periodsMoreKey = Key('rental-prepayment-periods-more');

  @override
  State<RentalPrepaymentSheet> createState() => _RentalPrepaymentSheetState();
}

class _RentalPrepaymentSheetState extends State<RentalPrepaymentSheet> {
  int _periods = RentalPrepaymentRules.minPeriods;
  RentalPrepaymentMethod _method = RentalPrepaymentMethod.cash;
  late DateTime _transferDate = TransferDate.dayOf(widget.today);

  int get _total => RentalPrepaymentRules.amountFor(_periods, widget.periodFee);

  bool get _withDate =>
      widget.showTransferDate && _method == RentalPrepaymentMethod.transfer;

  void _confirm() => Navigator.of(context).pop((
    periods: _periods,
    amount: _total,
    method: _method,
    transferDate: _withDate ? _transferDate : null,
  ));

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return SingleChildScrollView(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          0,
          24,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(RentalPrepaymentSheet.title, style: textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Cuota ${formatMoney(widget.periodFee)}',
              style: textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            Text('Cuotas', style: textTheme.labelLarge),
            const SizedBox(height: 4),
            QuantityStepper(
              value: _periods,
              min: RentalPrepaymentRules.minPeriods,
              max: RentalPrepaymentRules.maxPeriods,
              onChanged: (v) => setState(() => _periods = v),
              countKey: RentalPrepaymentSheet.periodsCountKey,
              fewerKey: RentalPrepaymentSheet.periodsFewerKey,
              moreKey: RentalPrepaymentSheet.periodsMoreKey,
            ),
            const SizedBox(height: 12),
            Text(
              'Total ${formatMoney(_total)}',
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            SegmentedButton<RentalPrepaymentMethod>(
              style: SegmentedButton.styleFrom(minimumSize: const Size(0, 48)),
              segments: [
                for (final m in RentalPrepaymentMethod.values)
                  ButtonSegment(value: m, label: Text(m.label)),
              ],
              selected: {_method},
              onSelectionChanged: (s) => setState(() => _method = s.single),
            ),
            if (_withDate) ...[
              const SizedBox(height: 12),
              TransferDateField(
                value: _transferDate,
                today: widget.today,
                onChanged: (d) => setState(() => _transferDate = d),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              'Queda a cuenta del alquiler, no como saldo a favor.',
              style: textTheme.bodySmall?.copyWith(fontSize: 12),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: RentalPrepaymentSheet.confirmKey,
                onPressed: _confirm,
                child: const Text('Confirmar adelanto'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
