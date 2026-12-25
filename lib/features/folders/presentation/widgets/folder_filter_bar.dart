import 'package:flutter/material.dart';

import 'package:app/core/widgets/filter_search_row.dart';

/// The filters over a weekday folder (S12): the same search field and
/// neighborhood button as Ruta, without status chips (folders have no visit
/// status) and, while something is filtered, how many customers show.
class FolderFilterBar extends StatelessWidget {
  const FolderFilterBar({
    super.key,
    required this.controller,
    required this.neighborhood,
    required this.shownCount,
    required this.totalCount,
    required this.onQueryChanged,
    required this.onClearQuery,
    required this.onPickNeighborhood,
    required this.onClearNeighborhood,
    required this.onClearAll,
  });

  final TextEditingController controller;
  final String? neighborhood;
  final int shownCount;
  final int totalCount;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onClearQuery;
  final VoidCallback onPickNeighborhood;
  final VoidCallback onClearNeighborhood;
  final VoidCallback onClearAll;

  static const searchFieldKey = Key('folder-search-field');
  static const neighborhoodButtonKey = Key('folder-neighborhood-button');

  bool get _filtering =>
      controller.text.trim().isNotEmpty || neighborhood != null;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        FilterSearchRow(
          controller: controller,
          hintText: 'Nombre, número o dirección',
          neighborhood: neighborhood,
          onQueryChanged: onQueryChanged,
          onClearQuery: onClearQuery,
          onPickNeighborhood: onPickNeighborhood,
          onClearNeighborhood: onClearNeighborhood,
          searchFieldKey: searchFieldKey,
          neighborhoodButtonKey: neighborhoodButtonKey,
        ),
        if (_filtering)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: FilterSummaryLine(
              label: '$shownCount de $totalCount clientes',
              onClearAll: onClearAll,
            ),
          ),
      ],
    );
  }
}
