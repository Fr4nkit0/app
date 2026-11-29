import 'package:flutter/material.dart';

import 'package:app/features/rentals/domain/models/rental_end_reason.dart';

/// What the driver chose to end a subscription with.
typedef EndRentalChoice = ({RentalEndReason reason, String? otherText});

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

/// Asks why the subscription ends (S13): a fixed list plus free text for
/// "Otro", which then cannot be empty. Returning the dispenser is recorded
/// apart, as a container return.
class EndRentalSheet extends StatefulWidget {
  const EndRentalSheet({super.key, required this.productName});

  final String productName;

  static const confirmKey = Key('end-rental-confirm');
  static const otherFieldKey = Key('end-rental-other');

  @override
  State<EndRentalSheet> createState() => _EndRentalSheetState();
}

class _EndRentalSheetState extends State<EndRentalSheet> {
  RentalEndReason? _reason;
  final _other = TextEditingController();

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  bool get _canConfirm => _reason?.reasonText(_other.text) != null;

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
          Text('Dar de baja el abono', style: textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            '${widget.productName}: no se cobran más meses. Si devuelve el '
            'dispenser, registralo aparte como devolución de envases.',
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
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: EndRentalSheet.confirmKey,
              onPressed: _canConfirm
                  ? () => Navigator.of(
                      context,
                    ).pop((reason: _reason!, otherText: _other.text))
                  : null,
              child: const Text('Dar de baja'),
            ),
          ),
        ],
      ),
    );
  }
}
