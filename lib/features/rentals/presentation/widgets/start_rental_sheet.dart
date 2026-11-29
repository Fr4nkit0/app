import 'package:flutter/material.dart';

import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/domain/rental_summary.dart';

/// What the driver chose to start a rental with.
typedef StartRentalChoice = ({
  String productId,
  bool dispenserDelivered,
  int bidones,
});

/// Opens the [StartRentalSheet]; null when the driver closes it.
Future<StartRentalChoice?> showStartRentalSheet(
  BuildContext context, {
  required List<RentalOffer> offers,
}) => showModalBottomSheet<StartRentalChoice>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => StartRentalSheet(offers: offers),
);

/// "Dar de alta el alquiler" (S17 a): confirms the rental product, whether
/// the dispenser is delivered now and how many of the included bidones the
/// driver leaves now (0 up to the included quantity; the rest stays in
/// favor). The first fee is charged by the server.
class StartRentalSheet extends StatefulWidget {
  const StartRentalSheet({super.key, required this.offers})
    : assert(offers.length > 0);

  final List<RentalOffer> offers;

  static const confirmKey = Key('start-rental-confirm');
  static const bidonesCountKey = Key('start-rental-bidones');
  static const fewerKey = Key('start-rental-fewer');
  static const moreKey = Key('start-rental-more');

  @override
  State<StartRentalSheet> createState() => _StartRentalSheetState();
}

class _StartRentalSheetState extends State<StartRentalSheet> {
  late RentalOffer _offer = widget.offers.first;
  bool _dispenserDelivered = true;
  late int _bidones = _offer.includedQuantity;

  void _select(RentalOffer offer) => setState(() {
    _offer = offer;
    _bidones = offer.includedQuantity;
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final max = _offer.includedQuantity;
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
          Text('Dar de alta el alquiler', style: textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'La primera cuota la carga el sistema y aparece en la cuenta al '
            'sincronizar.',
            style: textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          Text('Producto', style: textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final offer in widget.offers)
                ChoiceChip(
                  label: Text(offer.productName),
                  selected: offer == _offer,
                  onSelected: (_) => _select(offer),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Entregó el dispenser'),
            subtitle: const Text('Dispenser Frío y Calor'),
            value: _dispenserDelivered,
            onChanged: (v) => setState(() => _dispenserDelivered = v),
          ),
          if (max > 0) ...[
            const SizedBox(height: 8),
            Text('Bidones que deja ahora', style: textTheme.labelLarge),
            const SizedBox(height: 4),
            Row(
              children: [
                IconButton.filledTonal(
                  key: StartRentalSheet.fewerKey,
                  onPressed: _bidones > 0
                      ? () => setState(
                          () => _bidones = (_bidones - 1).clamp(0, max),
                        )
                      : null,
                  icon: const Icon(Icons.remove_rounded),
                  tooltip: 'Uno menos',
                ),
                SizedBox(
                  width: 48,
                  child: Text(
                    '$_bidones',
                    key: StartRentalSheet.bidonesCountKey,
                    textAlign: TextAlign.center,
                    style: textTheme.headlineSmall,
                  ),
                ),
                IconButton.filledTonal(
                  key: StartRentalSheet.moreKey,
                  onPressed: _bidones < max
                      ? () => setState(
                          () => _bidones = (_bidones + 1).clamp(0, max),
                        )
                      : null,
                  icon: const Icon(Icons.add_rounded),
                  tooltip: 'Uno más',
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              switch (bidonesPhrase(max - _bidones)) {
                final rest? => 'Incluye $max por mes. Quedan $rest.',
                null => 'Incluye $max por mes.',
              },
              style: textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: StartRentalSheet.confirmKey,
              onPressed: () => Navigator.of(context).pop((
                productId: _offer.productId,
                dispenserDelivered: _dispenserDelivered,
                bidones: _bidones,
              )),
              child: const Text('Dar de alta'),
            ),
          ),
        ],
      ),
    );
  }
}
