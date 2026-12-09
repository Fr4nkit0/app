import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';

/// One expense of the day: its category, note, where it stands and its
/// amount (struck through when cancelled). [onTap] is null when the driver
/// can do nothing with it (the office's, or cancelled).
class ExpenseTile extends StatelessWidget {
  const ExpenseTile({super.key, required this.expense, this.onTap});

  final DriverExpense expense;
  final VoidCallback? onTap;

  static String statusLabel(DriverExpense expense) => switch (expense) {
    DriverExpense(status: DriverExpenseStatus.cancelled) => 'Anulado',
    DriverExpense(origin: ExpenseOrigin.office) => 'Cargado por la oficina',
    DriverExpense(status: DriverExpenseStatus.pending) => 'Sin sincronizar',
    _ => 'Sincronizado',
  };

  static IconData _icon(ExpenseCategory category) => switch (category) {
    ExpenseCategory.cng => Icons.local_gas_station_outlined,
    ExpenseCategory.oil => Icons.oil_barrel_outlined,
    ExpenseCategory.food => Icons.restaurant_outlined,
    ExpenseCategory.other => Icons.receipt_long_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final cancelled = expense.status == DriverExpenseStatus.cancelled;
    final note = expense.note;

    return Material(
      color: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: tokens.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(_icon(expense.category), color: tokens.brandBlue),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      expense.category.label,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: tokens.ink,
                      ),
                    ),
                    if (note != null)
                      Text(
                        note,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    Text(
                      statusLabel(expense),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: cancelled
                            ? tokens.destructive
                            : tokens.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                formatMoney(expense.amount),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: cancelled ? tokens.textMuted : tokens.ink,
                  decoration: cancelled ? TextDecoration.lineThrough : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
