import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/widgets/core_search_bar.dart';

/// A list's search field with a neighborhood filter button next to it;
/// shared by the Ruta and Carpetas filters (S12).
class FilterSearchRow extends StatelessWidget {
  const FilterSearchRow({
    super.key,
    required this.controller,
    required this.hintText,
    required this.neighborhood,
    required this.onQueryChanged,
    required this.onClearQuery,
    required this.onPickNeighborhood,
    required this.onClearNeighborhood,
    this.searchFieldKey,
    this.neighborhoodButtonKey,
  });

  final TextEditingController controller;
  final String hintText;

  /// The picked neighborhood; null for every neighborhood.
  final String? neighborhood;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onClearQuery;
  final VoidCallback onPickNeighborhood;
  final VoidCallback onClearNeighborhood;
  final Key? searchFieldKey;
  final Key? neighborhoodButtonKey;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    return Row(
      children: [
        Expanded(
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => CoreSearchBar(
              key: searchFieldKey,
              controller: controller,
              hintText: hintText,
              fillColor: tokens.surface,
              onChanged: onQueryChanged,
              onClear: value.text.isEmpty ? null : onClearQuery,
            ),
          ),
        ),
        const SizedBox(width: 8),
        NeighborhoodFilterButton(
          key: neighborhoodButtonKey,
          neighborhood: neighborhood,
          onPick: onPickNeighborhood,
          onClear: onClearNeighborhood,
        ),
      ],
    );
  }
}

/// While a list is filtered: how much of it shows ([label], e.g.
/// "3 de 12 paradas") and a control that clears every filter.
class FilterSummaryLine extends StatelessWidget {
  const FilterSummaryLine({
    super.key,
    required this.label,
    required this.onClearAll,
  });

  final String label;
  final VoidCallback onClearAll;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: context.marilin.textMuted,
              fontSize: 13,
              fontWeight: FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        TextButton(
          onPressed: onClearAll,
          style: TextButton.styleFrom(minimumSize: const Size(48, 40)),
          child: const Text('Limpiar filtros'),
        ),
      ],
    );
  }
}

/// "Barrio" until one is picked; then the neighborhood with a clear
/// control. Tapping the label (re)opens the picker.
class NeighborhoodFilterButton extends StatelessWidget {
  const NeighborhoodFilterButton({
    super.key,
    required this.neighborhood,
    required this.onPick,
    required this.onClear,
  });

  final String? neighborhood;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final selected = neighborhood;
    if (selected == null) {
      return OutlinedButton.icon(
        onPressed: onPick,
        icon: const Icon(Icons.place_outlined, size: 20),
        label: const Text('Barrio'),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          foregroundColor: tokens.ink,
          side: BorderSide(color: tokens.border),
          backgroundColor: tokens.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
    }
    // An active filter reads as a filled pill: white on brand blue keeps
    // its contrast under glare in both themes.
    const onBlue = Colors.white;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 168, minHeight: 48),
      child: Material(
        color: MarilinColors.brandBlue,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        clipBehavior: Clip.antiAlias,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: InkWell(
                onTap: onPick,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.place, size: 18, color: onBlue),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          selected,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: onBlue,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Quitar barrio',
              onPressed: onClear,
              icon: const Icon(Icons.close, size: 18, color: onBlue),
              constraints: const BoxConstraints(minWidth: 40, minHeight: 48),
              padding: EdgeInsets.zero,
            ),
          ],
        ),
      ),
    );
  }
}
