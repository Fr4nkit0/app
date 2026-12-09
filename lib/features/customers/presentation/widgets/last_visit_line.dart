import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/history/domain/last_visit.dart';

/// "Última visita" with its day and what the customer took, or "No compró"
/// with the outcome (S5), e.g. "2/12 · 2 Bidón 20L, 1 Soda".
class LastVisitLine extends StatelessWidget {
  const LastVisitLine({super.key, required this.lastVisit, required this.now});

  final LastVisit lastVisit;

  /// Today, for "Hoy" and "Ayer".
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.history, size: 18, color: context.marilin.textMuted),
        const SizedBox(width: 8),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Última visita',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: context.marilin.textMuted,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${_dayLabel(lastVisit.date, now)} · ${_detail(lastVisit)}',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: context.marilin.inkSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _dayLabel(DateTime date, DateTime now) {
    final day = DateTime(date.year, date.month, date.day);
    final today = DateTime(now.year, now.month, now.day);
    if (day == today) return 'Hoy';
    if (day == DateTime(today.year, today.month, today.day - 1)) return 'Ayer';
    return '${day.day}/${day.month}';
  }

  static String _detail(LastVisit visit) {
    if (visit.bought) {
      return [
        for (final item in visit.items) '${item.quantity} ${item.productName}',
      ].join(', ');
    }
    return switch (visit.outcomeName) {
      final outcome? => 'No compró ($outcome)',
      null => 'No compró',
    };
  }
}
