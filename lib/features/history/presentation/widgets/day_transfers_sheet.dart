import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/history/domain/models/day_transfer.dart';

/// "Transferido el 05/12": the day [transfer] was transferred, or the day it
/// was collected when it has no transfer date (S3).
String transferredOnLabel(DayTransfer transfer) {
  final day = transfer.transferredOn;
  final dd = day.day.toString().padLeft(2, '0');
  final mm = day.month.toString().padLeft(2, '0');
  return 'Transferido el $dd/$mm';
}

/// Opens the detail of the day's [transfers] (S3).
Future<void> showDayTransfersSheet(
  BuildContext context,
  List<DayTransfer> transfers,
) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => DayTransfersSheet(transfers: transfers),
);

/// Each transfer collected today: customer, amount and the day it was
/// transferred (S3).
class DayTransfersSheet extends StatelessWidget {
  const DayTransfersSheet({super.key, required this.transfers});

  final List<DayTransfer> transfers;

  @override
  Widget build(BuildContext context) {
    final tokens = MarilinTokens.of(context);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.7;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'Transferencias cobradas',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: tokens.brandNavy,
                ),
              ),
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                itemCount: transfers.length,
                separatorBuilder: (_, _) =>
                    Divider(height: 1, color: tokens.border),
                itemBuilder: (_, index) =>
                    _TransferRow(transfer: transfers[index]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TransferRow extends StatelessWidget {
  const _TransferRow({required this.transfer});

  final DayTransfer transfer;

  @override
  Widget build(BuildContext context) {
    final tokens = MarilinTokens.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  transfer.customerName,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: tokens.brandNavy,
                  ),
                ),
                Text(
                  transferredOnLabel(transfer),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: tokens.textMuted,
                  ),
                ),
              ],
            ),
          ),
          Text(
            formatMoney(transfer.amount),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: tokens.brandNavy,
            ),
          ),
        ],
      ),
    );
  }
}
