import 'package:flutter/material.dart';

import 'package:app/core/widgets/filter_search_row.dart';
import 'package:app/features/route/domain/models/stop_status.dart';

/// The filters over the day's route: a customer search, a neighborhood
/// picker, status chips with their counts and, while something is
/// filtered, how many stops are shown.
class RouteFilterBar extends StatelessWidget {
  const RouteFilterBar({
    super.key,
    required this.controller,
    required this.neighborhood,
    required this.status,
    required this.statusCounts,
    required this.shownCount,
    required this.totalCount,
    required this.onQueryChanged,
    required this.onClearQuery,
    required this.onPickNeighborhood,
    required this.onClearNeighborhood,
    required this.onStatusChanged,
    required this.onClearAll,
    this.searchFieldKey,
  });

  final TextEditingController controller;
  final String? neighborhood;
  final StopStatus? status;

  /// Stops per status, with null for every stop.
  final Map<StopStatus?, int> statusCounts;
  final int shownCount;
  final int totalCount;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onClearQuery;
  final VoidCallback onPickNeighborhood;
  final VoidCallback onClearNeighborhood;
  final ValueChanged<StopStatus?> onStatusChanged;
  final VoidCallback onClearAll;
  final Key? searchFieldKey;

  static const neighborhoodButtonKey = Key('route-neighborhood-button');

  static const _statusLabels = <(StopStatus?, String)>[
    (null, 'Todas'),
    (StopStatus.pending, 'Pendientes'),
    (StopStatus.done, 'Visitadas'),
    (StopStatus.absent, 'Ausentes'),
    (StopStatus.rescheduled, 'Reprogramadas'),
  ];

  bool get _filtering =>
      controller.text.trim().isNotEmpty ||
      neighborhood != null ||
      status != null;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        FilterSearchRow(
          controller: controller,
          hintText: 'Nombre, teléfono o referencia',
          neighborhood: neighborhood,
          onQueryChanged: onQueryChanged,
          onClearQuery: onClearQuery,
          onPickNeighborhood: onPickNeighborhood,
          onClearNeighborhood: onClearNeighborhood,
          searchFieldKey: searchFieldKey,
          neighborhoodButtonKey: neighborhoodButtonKey,
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (value, label) in _statusLabels)
                if (value == null ||
                    (statusCounts[value] ?? 0) > 0 ||
                    status == value)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text('$label ${statusCounts[value] ?? 0}'),
                      selected: status == value,
                      showCheckmark: false,
                      onSelected: (_) => onStatusChanged(value),
                    ),
                  ),
            ],
          ),
        ),
        if (_filtering)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: FilterSummaryLine(
              label: shownCount == 1
                  ? '1 de $totalCount paradas'
                  : '$shownCount de $totalCount paradas',
              onClearAll: onClearAll,
            ),
          ),
      ],
    );
  }
}
