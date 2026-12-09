import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';

/// Bottom sheet to cancel an expense the server already holds, with a
/// required reason.
///
/// Presentational: [onSubmit] cancels it and resolves to the message to
/// show when it was refused, or null; the caller closes the sheet.
class CancelExpenseSheet extends StatefulWidget {
  const CancelExpenseSheet({
    super.key,
    required this.expense,
    required this.onSubmit,
  });

  static const reasonFieldKey = Key('cancel-expense-reason');

  final DriverExpense expense;
  final Future<String?> Function(String reason) onSubmit;

  @override
  State<CancelExpenseSheet> createState() => _CancelExpenseSheetState();
}

class _CancelExpenseSheetState extends State<CancelExpenseSheet> {
  final _reason = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.onSubmit(_reason.text);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final expense = widget.expense;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Anular gasto',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: tokens.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${expense.category.label} · ${formatMoney(expense.amount)}. '
            'Ya se sincronizó: queda anulado y deja de descontarse.',
            style: tokens.subtitle.copyWith(fontSize: 13),
          ),
          const SizedBox(height: 16),
          TextField(
            key: CancelExpenseSheet.reasonFieldKey,
            controller: _reason,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [LengthLimitingTextInputFormatter(500)],
            decoration: InputDecoration(
              labelText: 'Motivo',
              filled: true,
              fillColor: tokens.fill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: tokens.destructive,
              ),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _saving ? null : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: tokens.destructive,
              minimumSize: const Size(0, 52),
            ),
            child: const Text('Anular gasto'),
          ),
        ],
      ),
    );
  }
}
