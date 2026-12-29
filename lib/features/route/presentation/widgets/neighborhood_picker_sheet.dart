import 'package:flutter/material.dart';

import 'package:app/core/widgets/neighborhood_picker.dart';
import 'package:app/features/route/domain/models/route_stop_filter.dart';

/// Bottom sheet listing the neighborhoods of the day's route with their
/// stop counts; typing narrows the list and one tap picks a neighborhood.
class NeighborhoodPickerSheet extends StatelessWidget {
  const NeighborhoodPickerSheet({
    super.key,
    required this.neighborhoods,
    required this.selected,
    required this.onSelected,
  });

  final List<RouteNeighborhood> neighborhoods;
  final String? selected;

  /// The picked neighborhood; null for every neighborhood.
  final ValueChanged<String?> onSelected;

  static const searchFieldKey = Key('neighborhood-search-field');

  @override
  Widget build(BuildContext context) => NeighborhoodPicker(
    options: [
      for (final n in neighborhoods) NeighborhoodOption(n.name, n.stopCount),
    ],
    selected: selected,
    onSelected: onSelected,
    countLabel: (count) => count == 1 ? '1 parada' : '$count paradas',
    emptyMessage: 'Las paradas de hoy no tienen barrio cargado.',
    searchFieldKey: searchFieldKey,
  );
}
