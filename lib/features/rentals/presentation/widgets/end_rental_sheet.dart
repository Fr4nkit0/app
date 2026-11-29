import 'package:flutter/material.dart';

import 'package:app/features/rentals/domain/models/rental_end_reason.dart';

/// What the driver chose to end a rental with.
typedef EndRentalChoice = ({
  RentalEndReason reason,
  String? otherText,
  bool dispenserReturned,
});

/// Opens the [EndRentalSheet]; null when the driver closes it.
Future<EndRentalChoice?> showEndRentalSheet(
  BuildContext context, {
  required String productName,
}) => showModalBottomSheet<EndRentalChoice>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => EndRentalSheet(productName: productName),
);

/// Asks why the rental ends (S13, S16 c): a fixed list plus free text for
/// "Otro", which then cannot be empty, and whether the dispenser came back
/// ("¿Devolvió el dispenser?"), which must be answered.
class EndRentalSheet extends StatefulWidget {
  const EndRentalSheet({super.key, required this.productName});

  final String productName;

  static const confirmKey = Key('end-rental-confirm');
  static const otherFieldKey = Key('end-rental-other');
  static const returnedYesKey = Key('end-rental-returned-yes');
  static const returnedNoKey = Key('end-rental-returned-no');

  @override
  State<EndRentalSheet> createState() => _EndRentalSheetState();
}

class _EndRentalSheetState extends State<EndRentalSheet> {
  RentalEndReason? _reason;
  bool? _returned;
  final _other = TextEditingController();

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  bool get _canConfirm =>
      _reason?.reasonText(_other.text) != null && _returned != null;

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
          Text('¿Devolvió el dispenser?', style: textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                key: EndRentalSheet.returnedYesKey,
                label: const Text('Sí'),
                selected: _returned == true,
                onSelected: (_) => setState(() => _returned = true),
              ),
              ChoiceChip(
                key: EndRentalSheet.returnedNoKey,
                label: const Text('No'),
                selected: _returned == false,
                onSelected: (_) => setState(() => _returned = false),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: EndRentalSheet.confirmKey,
              onPressed: _canConfirm
                  ? () => Navigator.of(context).pop((
                      reason: _reason!,
                      otherText: _other.text,
                      dispenserReturned: _returned!,
                    ))
                  : null,
              child: const Text('Dar de baja'),
            ),
          ),
        ],
      ),
    );
  }
}
