import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/payments/domain/transfer_date.dart';

/// "Fecha de la transferencia": the day a transfer was made or notified
/// (S1, #15). Tapping it opens a date picker from
/// [TransferDate.maxDaysBefore] days before [today] up to [today]; the
/// chosen day comes back through [onChanged].
class TransferDateField extends StatelessWidget {
  const TransferDateField({
    super.key,
    required this.value,
    required this.today,
    required this.onChanged,
  });

  static const fieldKey = Key('transfer-date-field');
  static const label = 'Fecha de la transferencia';

  /// The chosen day.
  final DateTime value;

  /// The day the payment is registered: the latest day allowed.
  final DateTime today;

  final ValueChanged<DateTime> onChanged;

  /// "02/12/2026".
  static String format(DateTime day) =>
      '${day.day.toString().padLeft(2, '0')}/'
      '${day.month.toString().padLeft(2, '0')}/${day.year}';

  Future<void> _pick(BuildContext context) async {
    final first = TransferDate.earliestFor(today);
    final last = TransferDate.latestFor(today);
    final day = TransferDate.dayOf(value);
    final picked = await showDatePicker(
      context: context,
      initialDate: day.isBefore(first) || day.isAfter(last) ? last : day,
      firstDate: first,
      lastDate: last,
    );
    if (picked != null) onChanged(TransferDate.dayOf(picked));
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(10);
    return InkWell(
      key: fieldKey,
      borderRadius: radius,
      onTap: () => _pick(context),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          filled: true,
          fillColor: context.marilin.fill,
          suffixIcon: const Icon(Icons.calendar_today_outlined, size: 20),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
          border: OutlineInputBorder(
            borderRadius: radius,
            borderSide: BorderSide(color: context.marilin.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: radius,
            borderSide: BorderSide(color: context.marilin.border),
          ),
        ),
        child: Text(
          format(value),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
