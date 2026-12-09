import 'package:flutter/material.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/history/domain/models/day_cash.dart';
import 'package:app/features/history/domain/models/day_transfer.dart';
import 'package:app/features/history/domain/models/history_entry_type.dart';
import 'package:app/features/history/presentation/providers/paginated_history_provider.dart';
import 'package:app/features/history/presentation/widgets/day_transfers_sheet.dart';

class HistoryTodaySummaryRow extends StatelessWidget {
  const HistoryTodaySummaryRow({
    super.key,
    required this.summary,
    this.cash,
    this.transfers = const [],
    this.filter,
  });

  final HistoryTodaySummary summary;

  /// The history's type filter: a filtered list counts only its own kind;
  /// all kinds without one.
  final HistoryEntryType? filter;

  /// The day's cash to hand in (S2, #16; S6, #7; S3); null while it is
  /// read or outside the Cobros filter, which shows only the counts.
  final DayCash? cash;

  /// The day's transfers (S3), shown with the cash but never counted in it.
  final List<DayTransfer> transfers;

  @override
  Widget build(BuildContext context) {
    final counts = _counts(context);
    final cash = this.cash;
    if (cash == null) return counts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        counts,
        const SizedBox(height: 8),
        _DayCashCard(cash: cash, transfers: transfers),
      ],
    );
  }

  Widget _counts(BuildContext context) {
    final tokens = MarilinTokens.of(context);

    if (summary.totalActivity == 0) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tokens.border),
        ),
        child: Text(
          'Todavía no hay actividad registrada hoy.',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: tokens.textMuted,
          ),
        ),
      );
    }

    final sales = _SummaryChip(
      icon: Icons.shopping_cart_outlined,
      label: 'Ventas',
      value: summary.sales,
      accent: tokens.brandBlue,
    );
    final visits = _SummaryChip(
      icon: Icons.place_outlined,
      label: 'Visitas',
      value: summary.visits,
      accent: tokens.brandBlue,
    );
    final payments = _SummaryChip(
      icon: Icons.payments_outlined,
      label: 'Cobros',
      value: summary.payments,
      accent: tokens.destructive,
    );
    final deliveries = _SummaryChip(
      icon: Icons.water_drop_outlined,
      label: 'Entregas',
      value: summary.deliveries,
      accent: tokens.brandBlue,
    );
    final chips = switch (filter) {
      HistoryEntryType.sale => [sales],
      HistoryEntryType.visit => [visits],
      HistoryEntryType.payment => [payments],
      HistoryEntryType.delivery => [deliveries],
      _ => [sales, visits, payments],
    };

    return Row(
      children: [
        for (final (index, chip) in chips.indexed) ...[
          if (index > 0) const SizedBox(width: 8),
          Expanded(child: chip),
        ],
      ],
    );
  }
}

class _SummaryChip extends StatelessWidget {
  const _SummaryChip({
    required this.icon,
    required this.label,
    required this.value,
    required this.accent,
  });

  final IconData icon;
  final String label;
  final int value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final tokens = MarilinTokens.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: accent),
          const SizedBox(height: 6),
          Text(
            '$value',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: tokens.brandNavy,
              height: 1,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: tokens.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Cash collected, the rentals paid ahead in cash, expenses and the cash to
/// hand in, which may be negative; then the day's transfers apart (S3),
/// whose line opens their detail.
class _DayCashCard extends StatelessWidget {
  const _DayCashCard({required this.cash, required this.transfers});

  final DayCash cash;
  final List<DayTransfer> transfers;

  @override
  Widget build(BuildContext context) {
    final tokens = MarilinTokens.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        children: [
          _CashLine(
            label: 'Efectivo cobrado',
            value: formatMoney(cash.collected),
          ),
          if (cash.rentalPrepayments case final prepaid?) ...[
            const SizedBox(height: 4),
            _CashLine(
              label: 'Alquileres adelantados',
              value: formatMoney(prepaid),
            ),
          ],
          if (cash.showsExpenses) ...[
            const SizedBox(height: 4),
            _CashLine(
              label: 'Gastos',
              value: formatMoney(-cash.expenses),
              color: cash.expenses > 0 ? tokens.destructive : null,
            ),
          ],
          Divider(height: 14, color: tokens.border),
          _CashLine(
            label: 'Efectivo a rendir',
            value: formatMoney(cash.toHandIn),
            strong: true,
            color: cash.toHandIn < 0 ? tokens.destructive : null,
          ),
          Divider(height: 14, color: tokens.border),
          InkWell(
            onTap: transfers.isEmpty
                ? null
                : () => showDayTransfersSheet(context, transfers),
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  Expanded(
                    child: _CashLine(
                      label: 'Transferencias cobradas',
                      value: formatMoney(dayTransfersTotal(transfers)),
                    ),
                  ),
                  if (transfers.isNotEmpty)
                    Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: tokens.textMuted,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CashLine extends StatelessWidget {
  const _CashLine({
    required this.label,
    required this.value,
    this.strong = false,
    this.color,
  });

  final String label;
  final String value;
  final bool strong;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tokens = MarilinTokens.of(context);

    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: strong ? 14 : 13,
              fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
              color: strong ? tokens.brandNavy : tokens.textMuted,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: strong ? 16 : 14,
            fontWeight: strong ? FontWeight.w900 : FontWeight.w700,
            color: color ?? tokens.brandNavy,
          ),
        ),
      ],
    );
  }
}
