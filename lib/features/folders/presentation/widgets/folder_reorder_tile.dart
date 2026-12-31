import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/folders/domain/models/folder.dart';
import 'package:app/features/folders/presentation/widgets/folder_customer_tile.dart';

/// One customer in the order of a weekday folder (FT7 S5): its place, name,
/// address and time window, and the handle the driver drags it by. Compact
/// like the Ruta reorder tile, so the driver sees more of the day.
///
/// [index] is the customer's index in the list; the handle starts the drag
/// of that index, so the tile must be a direct child of a
/// [ReorderableListView]. The place shown is the index's 1-based one.
class FolderReorderTile extends StatelessWidget {
  const FolderReorderTile({
    super.key,
    required this.customer,
    required this.index,
  });

  final FolderCustomer customer;
  final int index;

  static Key handleKey(int serverCustomerId) =>
      ValueKey('folder-reorder-handle-$serverCustomerId');

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final window = folderWindowLabel(customer);
    final details = [
      folderAddressLabel(customer),
      if (window != null) '$window hs',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Material(
        color: tokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: tokens.border),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              const SizedBox(width: 12),
              _PlaceBadge(place: index + 1),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      customer.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: tokens.ink,
                      ),
                    ),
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
                ),
              ),
              ReorderableDragStartListener(
                key: handleKey(customer.serverCustomerId),
                index: index,
                child: Semantics(
                  label: 'Mover ${customer.name}',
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
  }
}

class _PlaceBadge extends StatelessWidget {
  const _PlaceBadge({required this.place});

  final int place;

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
        '$place',
        maxLines: 1,
        style: TextStyle(
          fontSize: place >= 100 ? 12 : 15,
          fontWeight: FontWeight.w800,
          color: context.marilin.vivid(MarilinColors.brandBlue),
        ),
      ),
    );
  }
}
