import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/presentation/failure_message.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/core/widgets/motion/appear.dart';
import 'package:app/core/widgets/motion/loading_skeleton.dart';
import 'package:app/core/widgets/motion/pressable.dart';
import 'package:app/core/widgets/screen_header.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';
import 'package:app/features/expenses/presentation/providers/driver_expense_providers.dart';
import 'package:app/features/expenses/presentation/widgets/cancel_expense_sheet.dart';
import 'package:app/features/expenses/presentation/widgets/expense_form_sheet.dart';
import 'package:app/features/expenses/presentation/widgets/expense_tile.dart';

/// The driver's expenses of the day (S2, #16) with their total: add one,
/// edit or delete it before the push, cancel it after; the office's are
/// read-only.
class ExpensesScreen extends ConsumerWidget {
  const ExpensesScreen({super.key});

  static const _saveFailed = 'No se guardó el gasto. Reintentá.';

  /// Fake rows the loading skeleton draws in the shape of the real list.
  static final _placeholderExpenses = [
    for (final (index, category) in [
      ExpenseCategory.cng,
      ExpenseCategory.food,
    ].indexed)
      DriverExpense(
        id: 'placeholder-$index',
        category: category,
        amount: 10000,
        spentAt: DateTime(2000),
        origin: ExpenseOrigin.driver,
        status: DriverExpenseStatus.pending,
      ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.marilin;
    final expenses = ref.watch(todayDriverExpensesProvider);

    return Scaffold(
      backgroundColor: tokens.scaffoldMuted,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ScreenHeader(
              title: 'Gastos',
              subtitle: 'Lo que gastaste hoy en la jornada',
              onBackPressed: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: switch (expenses) {
                AsyncData(:final value) => _ExpenseList(
                  expenses: value,
                  onTap: (expense) => _open(context, ref, expense),
                ),
                AsyncError() => Center(
                  child: Text(
                    'No se pudieron leer los gastos.',
                    style: tokens.subtitle.copyWith(fontSize: 14),
                  ),
                ),
                _ => LoadingSkeleton(
                  child: _ExpenseList(
                    expenses: _placeholderExpenses,
                    onTap: (_) {},
                    animated: false,
                  ),
                ),
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Pressable(
                child: FilledButton.icon(
                  onPressed: () => _add(context, ref),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Agregar gasto'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// What a tap on [expense] offers: an edit before the push, a
  /// cancellation after it.
  VoidCallback? _actionFor(
    BuildContext context,
    WidgetRef ref,
    DriverExpense expense,
  ) {
    if (expense.canEdit) return () => _edit(context, ref, expense);
    if (expense.canCancel) return () => _cancel(context, ref, expense);
    return null;
  }

  void _open(BuildContext context, WidgetRef ref, DriverExpense expense) =>
      _actionFor(context, ref, expense)?.call();

  Future<void> _sheet(BuildContext context, WidgetBuilder builder) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (sheetContext) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
          ),
          child: builder(sheetContext),
        ),
      );

  /// Runs [action]; closes [sheetContext] when it worked, or resolves to
  /// the driver-facing reason it did not.
  static Future<String?> _run(
    BuildContext sheetContext,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } catch (e) {
      return failureMessage(e, fallback: _saveFailed);
    }
    if (sheetContext.mounted) Navigator.of(sheetContext).pop();
    return null;
  }

  Future<void> _add(BuildContext context, WidgetRef ref) => _sheet(
    context,
    (sheetContext) => ExpenseFormSheet(
      onSubmit: (category, amount, note) => _run(
        sheetContext,
        () => ref
            .read(registerDriverExpenseUseCaseProvider)
            .execute(category: category, amount: amount, note: note),
      ),
    ),
  );

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    DriverExpense expense,
  ) => _sheet(
    context,
    (sheetContext) => ExpenseFormSheet(
      initial: expense,
      onSubmit: (category, amount, note) => _run(
        sheetContext,
        () => ref
            .read(editDriverExpenseUseCaseProvider)
            .execute(
              id: expense.id,
              category: category,
              amount: amount,
              note: note,
            ),
      ),
      onDelete: () => _delete(sheetContext, ref, expense),
    ),
  );

  Future<void> _delete(
    BuildContext sheetContext,
    WidgetRef ref,
    DriverExpense expense,
  ) async {
    final confirmed = await showDialog<bool>(
      context: sheetContext,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar gasto'),
        content: Text(
          '${expense.category.label} · ${formatMoney(expense.amount)}. '
          'Todavía no se sincronizó, así que se borra del teléfono.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Volver'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !sheetContext.mounted) return;
    final error = await _run(
      sheetContext,
      () => ref.read(deleteDriverExpenseUseCaseProvider).execute(expense.id),
    );
    if (error != null && sheetContext.mounted) {
      ScaffoldMessenger.maybeOf(
        sheetContext,
      )?.showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _cancel(
    BuildContext context,
    WidgetRef ref,
    DriverExpense expense,
  ) => _sheet(
    context,
    (sheetContext) => CancelExpenseSheet(
      expense: expense,
      onSubmit: (reason) => _run(
        sheetContext,
        () => ref
            .read(cancelDriverExpenseUseCaseProvider)
            .execute(expense.id, reason: reason),
      ),
    ),
  );
}

class _ExpenseList extends StatefulWidget {
  const _ExpenseList({
    required this.expenses,
    required this.onTap,
    this.animated = true,
  });

  final List<DriverExpense> expenses;
  final ValueChanged<DriverExpense> onTap;

  /// False draws every row at rest (the loading skeleton).
  final bool animated;

  @override
  State<_ExpenseList> createState() => _ExpenseListState();
}

class _ExpenseListState extends State<_ExpenseList> {
  /// Rows that already played their entrance: a row added later enters on
  /// its own, one rebuilt by a stream update does not replay it.
  final _shown = <String>{};

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final expenses = widget.expenses;
    final onTap = widget.onTap;
    // Only the rows never shown before enter, staggered among themselves.
    final entering = widget.animated
        ? [for (final e in expenses) e.id].where(_shown.add).toList()
        : const <String>[];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: [
        DayExpensesTotal(total: countedExpensesTotal(expenses)),
        const SizedBox(height: 12),
        if (expenses.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'Todavía no cargaste gastos hoy.',
              textAlign: TextAlign.center,
              style: tokens.subtitle.copyWith(fontSize: 14),
            ),
          ),
        for (final expense in expenses)
          Appear(
            key: ValueKey(expense.id),
            enabled: entering.contains(expense.id),
            index: entering.indexOf(expense.id).clamp(0, entering.length),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ExpenseTile(
                expense: expense,
                onTap: expense.canEdit || expense.canCancel
                    ? () => onTap(expense)
                    : null,
              ),
            ),
          ),
      ],
    );
  }
}

/// The day's expenses that still count, deducted from the cash to hand in.
class DayExpensesTotal extends StatelessWidget {
  const DayExpensesTotal({super.key, required this.total});

  final int total;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Total del día',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: tokens.ink,
                  ),
                ),
                Text(
                  'Se descuenta del efectivo a rendir.',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.textMuted,
                  ),
                ),
              ],
            ),
          ),
          Text(
            formatMoney(total),
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: tokens.ink,
            ),
          ),
        ],
      ),
    );
  }
}
