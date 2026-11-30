import 'package:flutter/material.dart';

/// A −/+ counter from [min] up to [max]; a dumb widget.
class QuantityStepper extends StatelessWidget {
  const QuantityStepper({
    super.key,
    required this.value,
    this.min = 0,
    required this.max,
    required this.onChanged,
    required this.countKey,
    required this.fewerKey,
    required this.moreKey,
  });

  final int value;
  final int min;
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
        onPressed: value > min
            ? () => onChanged((value - 1).clamp(min, max))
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
            ? () => onChanged((value + 1).clamp(min, max))
            : null,
        icon: const Icon(Icons.add_rounded),
        tooltip: 'Uno más',
      ),
    ],
  );
}
