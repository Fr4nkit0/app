import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/string_utils.dart';
import 'package:app/core/widgets/core_search_bar.dart';

/// A neighborhood a list can be narrowed to, with how many items it holds.
@immutable
class NeighborhoodOption {
  const NeighborhoodOption(this.name, this.count);

  final String name;
  final int count;
}

/// The body of a bottom sheet listing [options] with their counts; typing
/// narrows the list and one tap picks a neighborhood. Shared by the Ruta
/// and Carpetas filters (S12).
class NeighborhoodPicker extends StatefulWidget {
  const NeighborhoodPicker({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    required this.countLabel,
    required this.emptyMessage,
    this.searchFieldKey,
  });

  final List<NeighborhoodOption> options;
  final String? selected;

  /// The picked neighborhood; null for every neighborhood.
  final ValueChanged<String?> onSelected;

  /// How an option's count reads, e.g. "3 paradas".
  final String Function(int count) countLabel;

  /// What shows when there is no neighborhood at all.
  final String emptyMessage;
  final Key? searchFieldKey;

  /// The comparable form of a neighborhood name: accents and spacing are
  /// ignored; empty for none.
  static String keyOf(String? name) => name == null
      ? ''
      : StringUtils.removeDiacritics(name).replaceAll(RegExp(r'\s+'), ' ');

  @override
  State<NeighborhoodPicker> createState() => _NeighborhoodPickerState();
}

class _NeighborhoodPickerState extends State<NeighborhoodPicker> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  List<NeighborhoodOption> get _matching => [
    for (final n in widget.options)
      if (StringUtils.wordStartMatch(_controller.text, n.name)) n,
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final matching = _matching;
    final selectedKey = NeighborhoodPicker.keyOf(widget.selected);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Text(
                'Elegí un barrio',
                style: TextStyle(
                  color: tokens.ink,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (widget.options.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: CoreSearchBar(
                  key: widget.searchFieldKey,
                  controller: _controller,
                  hintText: 'Buscar barrio',
                  onChanged: (_) => setState(() {}),
                  onClear: _controller.text.isEmpty
                      ? null
                      : () => setState(_controller.clear),
                ),
              ),
            Flexible(
              child: widget.options.isEmpty
                  ? _Message(widget.emptyMessage)
                  : matching.isEmpty
                  ? _Message('Ningún barrio coincide.')
                  : ListView(
                      shrinkWrap: true,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      children: [
                        if (widget.selected != null && _controller.text.isEmpty)
                          _NeighborhoodTile(
                            label: 'Todos los barrios',
                            selected: false,
                            onTap: () => widget.onSelected(null),
                          ),
                        for (final n in matching)
                          _NeighborhoodTile(
                            label: n.name,
                            countLabel: widget.countLabel(n.count),
                            selected:
                                NeighborhoodPicker.keyOf(n.name) == selectedKey,
                            onTap: () => widget.onSelected(n.name),
                          ),
                        const SizedBox(height: 8),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NeighborhoodTile extends StatelessWidget {
  const _NeighborhoodTile({
    required this.label,
    required this.selected,
    required this.onTap,
    this.countLabel,
  });

  final String label;
  final String? countLabel;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final blue = tokens.vivid(MarilinColors.brandBlue);
    final countLabel = this.countLabel;
    return ListTile(
      minTileHeight: 56,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      selected: selected,
      selectedTileColor: blue.withValues(alpha: 0.10),
      onTap: onTap,
      title: Text(
        label,
        style: TextStyle(
          color: selected ? blue : tokens.ink,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          fontSize: 16,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (countLabel != null)
            Text(
              countLabel,
              style: TextStyle(
                color: tokens.textMuted,
                fontSize: 13,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          if (selected) ...[
            const SizedBox(width: 8),
            Icon(Icons.check, color: blue, size: 20),
          ],
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
    child: Text(
      text,
      style: TextStyle(color: context.marilin.textMuted, fontSize: 14),
    ),
  );
}
