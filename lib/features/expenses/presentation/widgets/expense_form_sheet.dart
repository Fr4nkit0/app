import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_input.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';
import 'package:app/features/payments/presentation/widgets/amount_field.dart';

/// Saves what the sheet holds; resolves to the message to show when it was
/// not saved, or null when it was.
typedef ExpenseSubmit =
    Future<String?> Function(ExpenseCategory category, int amount, String note);

/// Bottom sheet to load a new expense, or to correct one not pushed yet
/// ([initial]); [onDelete] offers removing it.
///
/// Presentational: the caller validates and saves through [onSubmit] and
/// closes the sheet; a refused save keeps it open with the reason.
class ExpenseFormSheet extends StatefulWidget {
  const ExpenseFormSheet({
    super.key,
    required this.onSubmit,
    this.initial,
    this.onDelete,
  });

  static const amountFieldKey = Key('expense-amount');
  static const noteFieldKey = Key('expense-note');
  static const saveButtonKey = Key('expense-save');

  final ExpenseSubmit onSubmit;
  final DriverExpense? initial;
  final VoidCallback? onDelete;

  @override
  State<ExpenseFormSheet> createState() => _ExpenseFormSheetState();
}

class _ExpenseFormSheetState extends State<ExpenseFormSheet> {
  late ExpenseCategory _category;
  late final TextEditingController _amount;
  late final TextEditingController _note;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _category = initial?.category ?? ExpenseCategory.cng;
    _amount = TextEditingController(
      text: initial == null ? '' : formatMoneyInput(initial.amount),
    );
    _note = TextEditingController(text: initial?.note ?? '');
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    // An amount that does not parse is refused by the same rule as 0.
    final error = await widget.onSubmit(
      _category,
      parseMoneyInput(_amount.text) ?? 0,
      _note.text,
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final editing = widget.initial != null;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            editing ? 'Editar gasto' : 'Nuevo gasto',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: tokens.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Se descuenta del efectivo a rendir.',
            style: tokens.subtitle.copyWith(fontSize: 13),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final category in ExpenseCategory.values)
                ChoiceChip(
                  label: Text(
                    category.label,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  selected: _category == category,
                  onSelected: (_) => setState(() => _category = category),
                ),
            ],
          ),
          const SizedBox(height: 16),
          AmountField(
            key: ExpenseFormSheet.amountFieldKey,
            label: 'Monto',
            controller: _amount,
          ),
          const SizedBox(height: 12),
          TextField(
            key: ExpenseFormSheet.noteFieldKey,
            controller: _note,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [LengthLimitingTextInputFormatter(500)],
            decoration: InputDecoration(
              labelText: _category == ExpenseCategory.other
                  ? 'Nota (obligatoria)'
                  : 'Nota (opcional)',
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
            key: ExpenseFormSheet.saveButtonKey,
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
            child: const Text('Guardar'),
          ),
          if (widget.onDelete != null) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _saving ? null : widget.onDelete,
              style: TextButton.styleFrom(
                foregroundColor: tokens.destructive,
                minimumSize: const Size(0, 48),
              ),
              icon: const Icon(Icons.delete_outline_rounded),
              label: const Text('Eliminar gasto'),
            ),
          ],
        ],
      ),
    );
  }
}
