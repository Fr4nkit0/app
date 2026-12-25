import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/folders/presentation/widgets/folder_day_selector.dart';

/// The Carpetas header, like Ruta's (S14): the sync control top right,
/// the large title and, under it, a calendar line with the shown day and
/// its customer count ("Viernes · 23 clientes").
class FolderHeader extends StatelessWidget {
  const FolderHeader({
    super.key,
    required this.syncControl,
    this.dayOfWeek,
    this.count,
  });

  /// The sync status control, as Ruta places it.
  final Widget syncControl;

  /// The shown day; null while no folders are loaded.
  final int? dayOfWeek;

  /// The shown day's customers; null while no folders are loaded.
  final int? count;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final day = dayOfWeek;
    final customers = count;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // The sync control owns the top row, so its texts never shrink.
          Align(alignment: Alignment.centerRight, child: syncControl),
          const SizedBox(height: 10),
          Text(
            'Carpetas',
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w900,
              color: tokens.ink,
              fontSize: 26,
            ),
          ),
          if (day != null && customers != null) ...[
            const SizedBox(height: 3),
            Row(
              children: [
                Icon(
                  Icons.calendar_month_outlined,
                  size: 15,
                  color: tokens.textMuted,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    '${folderDayTitle(day)} · '
                    '${folderCustomerCount(customers)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      color: tokens.inkSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
