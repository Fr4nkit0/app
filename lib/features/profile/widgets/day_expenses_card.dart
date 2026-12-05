import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';
import 'package:app/features/expenses/presentation/providers/driver_expense_providers.dart';
import 'package:app/features/expenses/presentation/screens/expenses_screen.dart';

/// Reads today's expenses and opens [ExpensesScreen] (S2, #16).
class DayExpensesCardContainer extends ConsumerWidget {
  const DayExpensesCardContainer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expenses = ref.watch(todayDriverExpensesProvider).value;
    return DayExpensesCard(
      total: expenses == null ? null : countedExpensesTotal(expenses),
      count: expenses?.where((e) => e.counts).length ?? 0,
      onOpen: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const ExpensesScreen())),
    );
  }
}

/// The day's expenses total with the way into the list.
class DayExpensesCard extends StatelessWidget {
  const DayExpensesCard({
    super.key,
    required this.total,
    required this.count,
    required this.onOpen,
  });

  /// Null while it is read.
  final int? total;
  final int count;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Gastos del día',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: tokens.ink,
                      ),
                    ),
                    Text(
                      count == 1 ? '1 gasto' : '$count gastos',
                      style: tokens.subtitle.copyWith(fontSize: 12),
                    ),
                  ],
                ),
              ),
              Text(
                total == null ? '…' : formatMoney(total!),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: tokens.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onOpen,
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
            icon: const Icon(Icons.receipt_long_outlined),
            label: const Text('Ver gastos'),
          ),
        ],
      ),
    );
  }
}
