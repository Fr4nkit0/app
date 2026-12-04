import 'package:flutter/material.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/domain/return_locks.dart';

/// The catalog carries no icon: types alternate the jug and bottle icons in
/// catalog order.
IconData containerTypeIcon(int position) =>
    position.isEven ? Icons.water_drop_outlined : Icons.local_drink_outlined;

/// Asks how many containers of each type the customer hands back; only the
/// types the customer holds (custody above 0) are listed, the skeleton
/// ([ContainerType.skeletonCode]) included, each from 0 up to the
/// customer's [custody] of it (S4). Nothing is delivered here; only a sale
/// lends skeletons.
///
/// A type in [lockedTypes] (the dispenser of the customer's active rental)
/// stays at 0 with the hint [lockedReturnHint]: it only comes back with the
/// rental's ending (S12 b).
class ContainerReturnDialog extends StatefulWidget {
  const ContainerReturnDialog({
    super.key,
    required this.containerTypes,
    required this.custody,
    required this.onConfirm,
    this.initialReturns = const {},
    this.lockedTypes = const {},
    this.title = 'Registrar Retorno de Envases',
    this.message =
        'Ajustá la cantidad de envases vacíos que devuelve el cliente.',
    this.confirmLabel = 'Guardar',
  });

  final List<ContainerType> containerTypes;

  /// Containers the customer holds, by container code.
  final Map<String, int> custody;

  /// Returns per container code to start from; 0 when absent. Values above
  /// the customer's [custody] start at the custody.
  final Map<String, int> initialReturns;

  /// Container codes that cannot be returned here; always 0.
  final Set<String> lockedTypes;

  /// Receives the returns of every listed type, by container code.
  final ValueChanged<Map<String, int>> onConfirm;

  final String title;
  final String message;
  final String confirmLabel;

  @override
  State<ContainerReturnDialog> createState() => _ContainerReturnDialogState();
}

class _ContainerReturnDialogState extends State<ContainerReturnDialog> {
  static const _noCustodyMessage = 'El cliente no tiene envases en custodia.';

  int _held(ContainerType type) => widget.custody[type.code] ?? 0;

  int _maxReturn(ContainerType type) {
    if (widget.lockedTypes.contains(type.code)) return 0;
    final held = _held(type);
    return held > 0 ? held : 0;
  }

  /// Derived on every build: the catalog and the custody may arrive after
  /// the dialog opens.
  List<ContainerType> get _listed => [
    for (final type in widget.containerTypes)
      if (_held(type) > 0) type,
  ];

  /// The counts the driver changed, by container code.
  final Map<String, int> _changed = {};

  /// The count of [type], from the [ContainerReturnDialog.initialReturns]
  /// until changed, always within 0 and the most it can return; a type
  /// locked after it was counted goes as 0.
  int _returned(ContainerType type) =>
      (_changed[type.code] ?? widget.initialReturns[type.code] ?? 0).clamp(
        0,
        _maxReturn(type),
      );

  @override
  Widget build(BuildContext context) {
    final listed = _listed;
    return AlertDialog(
      title: Text(
        widget.title,
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.message,
              style: TextStyle(color: context.marilin.textMuted, fontSize: 14),
            ),
            const SizedBox(height: 16),
            if (listed.isEmpty)
              Text(
                _noCustodyMessage,
                style: TextStyle(
                  color: context.marilin.textMuted,
                  fontSize: 14,
                ),
              ),
            for (final type in listed)
              _ReturnRow(
                label: type.label,
                returned: _returned(type),
                max: _maxReturn(type),
                hint: widget.lockedTypes.contains(type.code)
                    ? lockedReturnHint
                    : null,
                onChanged: (value) =>
                    setState(() => _changed[type.code] = value),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          // With nothing listed there is nothing to save.
          onPressed: listed.isEmpty
              ? null
              : () => widget.onConfirm(
                  Map.unmodifiable({
                    for (final type in _listed) type.code: _returned(type),
                  }),
                ),
          style: FilledButton.styleFrom(
            backgroundColor: MarilinColors.brandBlue,
          ),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _ReturnRow extends StatelessWidget {
  const _ReturnRow({
    required this.label,
    required this.returned,
    required this.max,
    required this.onChanged,
    this.hint,
  });

  final String label;
  final int returned;
  final int max;
  final ValueChanged<int> onChanged;

  /// Why the count cannot move, under the label.
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                if (hint case final hint?)
                  Text(
                    hint,
                    style: TextStyle(
                      color: context.marilin.textMuted,
                      fontSize: 13,
                    ),
                  ),
              ],
            ),
          ),
          Row(
            children: [
              IconButton(
                tooltip: 'Restar',
                onPressed: returned > 0 ? () => onChanged(returned - 1) : null,
                icon: const Icon(Icons.remove_circle_outline),
                color: MarilinColors.destructive,
              ),
              SizedBox(
                width: 32,
                child: Text(
                  '$returned',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Sumar',
                onPressed: returned < max
                    ? () => onChanged(returned + 1)
                    : null,
                icon: const Icon(Icons.add_circle_outline),
                color: MarilinColors.brandBlue,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
