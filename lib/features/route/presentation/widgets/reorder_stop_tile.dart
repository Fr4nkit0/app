import 'package:flutter/material.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/route/domain/models/route_stop.dart';

/// One stop in the reorder list: its route number, customer, address,
/// informative scheduled time and the handle the driver drags it by.
///
/// A [fixed] stop (already closed) is dimmed and has no handle: it keeps
/// its place and cannot be dragged (S1).
///
/// [index] is the stop's index in the list; the handle starts the drag of
/// that index, so the tile must be a direct child of a [ReorderableListView].
/// [number] is the route number the stop gets at that index (S4); it
/// defaults to the index's 1-based place.
class ReorderStopTile extends StatelessWidget {
  const ReorderStopTile({
    super.key,
    required this.stop,
    required this.index,
    this.number,
    this.fixed = false,
  });

  final RouteStop stop;
  final int index;
  final int? number;
  final bool fixed;

  static Key handleKey(String stopId) => ValueKey('reorder-handle-$stopId');

  static Key numberKey(String stopId) => ValueKey('reorder-number-$stopId');

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final street = _primaryStreet();
    final timeLabel = stop.timeLabel;
    final details = [
      ?street,
      if (timeLabel != null) '$timeLabel hs',
    ].join(' · ');

    final tile = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Material(
        color: tokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: tokens.border),
        ),
        child: ConstrainedBox(
          // Compact on purpose: the driver sees more of the stack while
          // dragging; the handle keeps a 48dp touch target.
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              const SizedBox(width: 12),
              _PositionBadge(
                textKey: numberKey(stop.id),
                position: number ?? index + 1,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      stop.customer.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: tokens.ink,
                      ),
                    ),
                    if (details.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        details,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: tokens.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (fixed)
                Semantics(
                  label: 'Parada cerrada, queda en su lugar',
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Icon(
                      Icons.lock_outline_rounded,
                      size: 22,
                      color: tokens.textMuted,
                    ),
                  ),
                )
              else
                ReorderableDragStartListener(
                  key: handleKey(stop.id),
                  index: index,
                  child: Semantics(
                    label: 'Mover ${stop.customer.name}',
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Icon(
                        Icons.drag_handle_rounded,
                        size: 28,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
    return fixed ? Opacity(opacity: 0.55, child: tile) : tile;
  }

  String? _primaryStreet() {
    final addresses = stop.customer.addresses;
    if (addresses.isEmpty) return null;
    final address =
        addresses.where((a) => a.isPrimary).firstOrNull ?? addresses.first;
    final street = address.street?.trim();
    return (street == null || street.isEmpty) ? null : street;
  }
}

class _PositionBadge extends StatelessWidget {
  const _PositionBadge({required this.textKey, required this.position});

  final Key textKey;
  final int position;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 32,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: MarilinColors.brandBlue.withValues(alpha: 0.12),
        shape: BoxShape.circle,
      ),
      child: Text(
        '$position',
        key: textKey,
        maxLines: 1,
        style: TextStyle(
          fontSize: position >= 100 ? 12 : 15,
          fontWeight: FontWeight.w800,
          color: MarilinColors.brandBlue,
        ),
      ),
    );
  }
}
