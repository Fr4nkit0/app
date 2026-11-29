import 'package:flutter/material.dart';

import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/domain/rental_summary.dart';

/// What the driver chose to start a rental with.
typedef StartRentalChoice = ({
  String productId,
  bool dispenserDelivered,
  int bidones,

  /// Containers the customer hands back now, by container code; only
  /// quantities above zero (S6 a).
  Map<String, int> returns,
});

/// Opens the [StartRentalSheet]; null when the driver closes it.
Future<StartRentalChoice?> showStartRentalSheet(
  BuildContext context, {
  required List<RentalOffer> offers,
  required List<ContainerType> containerTypes,
  required Map<String, int> custody,
}) => showModalBottomSheet<StartRentalChoice>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => StartRentalSheet(
    offers: offers,
    containerTypes: containerTypes,
    custody: custody,
  ),
);

/// "Dar de alta el alquiler" (S17 a): confirms the rental product, whether
/// the dispenser is delivered now and how many of the included bidones the
/// driver leaves now (0 up to the included quantity; the rest stays in
/// favor). The first fee is charged by the server.
///
/// "Envases que devuelve" (S6 a) lists the catalog types the customer held
/// before the start, each from 0 up to that custody; hidden when they hold
/// nothing.
class StartRentalSheet extends StatefulWidget {
  const StartRentalSheet({
    super.key,
    required this.offers,
    required this.containerTypes,
    required this.custody,
  }) : assert(offers.length > 0);

  final List<RentalOffer> offers;

  /// The container types catalog, in its order.
  final List<ContainerType> containerTypes;

  /// Containers of each code the customer holds before the start.
  final Map<String, int> custody;

  static const confirmKey = Key('start-rental-confirm');
  static const bidonesCountKey = Key('start-rental-bidones');
  static const fewerKey = Key('start-rental-fewer');
  static const moreKey = Key('start-rental-more');
  static Key returnCountKey(String code) =>
      ValueKey('start-rental-return-$code');
  static Key returnFewerKey(String code) =>
      ValueKey('start-rental-return-fewer-$code');
  static Key returnMoreKey(String code) =>
      ValueKey('start-rental-return-more-$code');

  @override
  State<StartRentalSheet> createState() => _StartRentalSheetState();
}

class _StartRentalSheetState extends State<StartRentalSheet> {
  late RentalOffer _offer = widget.offers.first;
  bool _dispenserDelivered = true;
  late int _bidones = _offer.includedQuantity;
  final _returns = <String, int>{};

  /// The catalog types held before the start, with their custody.
  late final List<(ContainerType, int)> _returnable = [
    for (final type in widget.containerTypes)
      if ((widget.custody[type.code] ?? 0) case final held when held > 0)
        (type, held),
  ];

  void _select(RentalOffer offer) => setState(() {
    _offer = offer;
    _bidones = offer.includedQuantity;
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final max = _offer.includedQuantity;
    // Scrolls when the returnable types make it taller than the screen.
    return SingleChildScrollView(
      child: Padding(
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
              _QuantityStepper(
                value: _bidones,
                max: max,
                onChanged: (v) => setState(() => _bidones = v),
                countKey: StartRentalSheet.bidonesCountKey,
                fewerKey: StartRentalSheet.fewerKey,
                moreKey: StartRentalSheet.moreKey,
              ),
              const SizedBox(height: 4),
              Text(switch (bidonesPhrase(max - _bidones)) {
                final rest? => 'Incluye $max por mes. Quedan $rest.',
                null => 'Incluye $max por mes.',
              }, style: textTheme.bodySmall),
            ],
            if (_returnable.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('Envases que devuelve', style: textTheme.labelLarge),
              for (final (type, held) in _returnable)
                Row(
                  children: [
                    Expanded(
                      child: Text(type.label, style: textTheme.bodyLarge),
                    ),
                    _QuantityStepper(
                      value: _returns[type.code] ?? 0,
                      max: held,
                      onChanged: (v) => setState(() => _returns[type.code] = v),
                      countKey: StartRentalSheet.returnCountKey(type.code),
                      fewerKey: StartRentalSheet.returnFewerKey(type.code),
                      moreKey: StartRentalSheet.returnMoreKey(type.code),
                    ),
                  ],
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
                  returns: {
                    for (final entry in _returns.entries)
                      if (entry.value > 0) entry.key: entry.value,
                  },
                )),
                child: const Text('Dar de alta'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A −/+ counter from 0 up to [max].
class _QuantityStepper extends StatelessWidget {
  const _QuantityStepper({
    required this.value,
    required this.max,
    required this.onChanged,
    required this.countKey,
    required this.fewerKey,
    required this.moreKey,
  });

  final int value;
  final int max;
  final ValueChanged<int> onChanged;
  final Key countKey;
  final Key fewerKey;
  final Key moreKey;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton.filledTonal(
        key: fewerKey,
        onPressed: value > 0
            ? () => onChanged((value - 1).clamp(0, max))
            : null,
        icon: const Icon(Icons.remove_rounded),
        tooltip: 'Uno menos',
      ),
      SizedBox(
        width: 48,
        child: Text(
          '$value',
          key: countKey,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
      ),
      IconButton.filledTonal(
        key: moreKey,
        onPressed: value < max
            ? () => onChanged((value + 1).clamp(0, max))
            : null,
        icon: const Icon(Icons.add_rounded),
        tooltip: 'Uno más',
      ),
    ],
  );
}
