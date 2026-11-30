import 'package:flutter/material.dart';

import 'package:app/features/rentals/domain/models/rental_end_reason.dart';
import 'package:app/features/rentals/presentation/widgets/quantity_stepper.dart';

/// What the driver chose to end a rental with.
typedef EndRentalChoice = ({
  RentalEndReason reason,
  String? otherText,

  /// Dispensers that came back, 0..the ones the rental covers.
  int dispensersReturned,
});

/// Opens the [EndRentalSheet]; null when the driver closes it.
Future<EndRentalChoice?> showEndRentalSheet(
  BuildContext context, {
  required String productName,
  int quantity = 1,
}) => showModalBottomSheet<EndRentalChoice>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => EndRentalSheet(productName: productName, quantity: quantity),
);

/// Asks why the rental ends (S13, S16 c): a fixed list plus free text for
/// "Otro", which then cannot be empty, and whether the dispenser came back
/// ("¿Devolvió el dispenser?"). That starts on Sí (S12 c); choosing No asks
/// first, since the dispenser then stays in custody without a rental.
///
/// A rental of more than one dispenser (S14, S15) asks instead how many
/// come back ("¿Cuántos dispensers devuelve?", 0 up to the [quantity] it
/// covers, all by default); confirming fewer asks first, since the rest
/// stay in custody without a rental.
class EndRentalSheet extends StatefulWidget {
  const EndRentalSheet({
    super.key,
    required this.productName,
    this.quantity = 1,
  });

  final String productName;

  /// Dispensers the rental covers.
  final int quantity;

  static const confirmKey = Key('end-rental-confirm');
  static const otherFieldKey = Key('end-rental-other');
  static const returnedYesKey = Key('end-rental-returned-yes');
  static const returnedNoKey = Key('end-rental-returned-no');
  static const returnedCountKey = Key('end-rental-returned-count');
  static const returnedFewerKey = Key('end-rental-returned-fewer');
  static const returnedMoreKey = Key('end-rental-returned-more');

  /// What confirming fewer than all asks before it is taken, with the
  /// [kept] dispensers that stay.
  static String keepDispensersQuestion(int kept) =>
      'Quedan ${kept == 1 ? '1 dispenser' : '$kept dispensers'} en comodato '
      'sin alquiler. ¿Confirmás?';

  /// What choosing No asks before it is taken.
  static const keepDispenserQuestion =
      'El dispenser queda en comodato sin alquiler. ¿Confirmás?';

  @override
  State<EndRentalSheet> createState() => _EndRentalSheetState();
}

class _EndRentalSheetState extends State<EndRentalSheet> {
  RentalEndReason? _reason;
  bool _returned = true;
  late int _returnedCount = widget.quantity;
  final _other = TextEditingController();

  bool get _asksCount => widget.quantity > 1;

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  bool get _canConfirm => _reason?.reasonText(_other.text) != null;

  /// No only once the driver confirms the dispenser stays with the
  /// customer.
  Future<void> _chooseNotReturned() async {
    if (!_returned) return;
    if (!await _confirmKept(EndRentalSheet.keepDispenserQuestion)) return;
    if (!mounted) return;
    setState(() => _returned = false);
  }

  /// Ends with the chosen dispensers; fewer than all only once the driver
  /// confirms the rest stay with the customer.
  Future<void> _confirm() async {
    final returned = _asksCount ? _returnedCount : (_returned ? 1 : 0);
    if (_asksCount && returned < widget.quantity) {
      final kept = widget.quantity - returned;
      if (!await _confirmKept(EndRentalSheet.keepDispensersQuestion(kept))) {
        return;
      }
      if (!mounted) return;
    }
    Navigator.of(context).pop((
      reason: _reason!,
      otherText: _other.text,
      dispensersReturned: returned,
    ));
  }

  Future<bool> _confirmKept(String question) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text(question),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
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
          Text('Dar de baja el alquiler', style: textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            '${widget.productName}: no se cobran más cuotas.',
            style: textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          Text('Motivo', style: textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final reason in RentalEndReason.values)
                ChoiceChip(
                  label: Text(reason.label),
                  selected: _reason == reason,
                  onSelected: (_) => setState(() => _reason = reason),
                ),
            ],
          ),
          if (_reason == RentalEndReason.other) ...[
            const SizedBox(height: 12),
            TextField(
              key: EndRentalSheet.otherFieldKey,
              controller: _other,
              autofocus: true,
              maxLength: 500,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Escribí el motivo',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
          const SizedBox(height: 16),
          if (_asksCount) ...[
            Text('¿Cuántos dispensers devuelve?', style: textTheme.labelLarge),
            const SizedBox(height: 4),
            QuantityStepper(
              value: _returnedCount,
              max: widget.quantity,
              onChanged: (v) => setState(() => _returnedCount = v),
              countKey: EndRentalSheet.returnedCountKey,
              fewerKey: EndRentalSheet.returnedFewerKey,
              moreKey: EndRentalSheet.returnedMoreKey,
            ),
          ] else ...[
            Text('¿Devolvió el dispenser?', style: textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  key: EndRentalSheet.returnedYesKey,
                  label: const Text('Sí'),
                  selected: _returned,
                  onSelected: (_) => setState(() => _returned = true),
                ),
                ChoiceChip(
                  key: EndRentalSheet.returnedNoKey,
                  label: const Text('No'),
                  selected: !_returned,
                  onSelected: (_) => _chooseNotReturned(),
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: EndRentalSheet.confirmKey,
              onPressed: _canConfirm ? _confirm : null,
              child: const Text('Dar de baja'),
            ),
          ),
        ],
      ),
    );
  }
}
