import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';

/// Small uppercase label that opens a section of the stop list, with how
/// many stops the section holds (S5).
class RouteSectionHeader extends StatelessWidget {
  const RouteSectionHeader({
    super.key,
    required this.title,
    required this.count,
  });

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    return Semantics(
      header: true,
      label: '$title, $count ${count == 1 ? 'parada' : 'paradas'}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
        child: Row(
          children: [
            Flexible(
              child: Text(
                title.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: tokens.textMuted,
                  letterSpacing: 1.0,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: tokens.fill,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: tokens.border),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: tokens.inkSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
