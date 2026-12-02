import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';

/// "¿Cuándo lo visitás?" for a customer signed up from the route
/// (field-test-4 S7, L11): today, joining today's route, or another day
/// through the weekly preferences.
class RouteVisitChoice extends StatelessWidget {
  const RouteVisitChoice({
    super.key,
    required this.visitToday,
    required this.todayName,
    required this.canJoinToday,
    required this.onChanged,
  });

  /// Shown when today's route cannot take the customer.
  static const noRouteToday = 'No tenés una ruta de hoy para sumarlo.';

  final bool visitToday;

  /// Today's weekday as the driver reads it ("Miércoles").
  final String todayName;

  /// Whether today's route can take the customer; null while it is read.
  final bool? canJoinToday;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '¿Cuándo lo visitás?',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(minimumSize: const Size(0, 48)),
          segments: const [
            ButtonSegment(
              value: true,
              label: Text('Hoy'),
              icon: Icon(Icons.today_rounded),
            ),
            ButtonSegment(
              value: false,
              label: Text('Otro día'),
              icon: Icon(Icons.event_repeat_rounded),
            ),
          ],
          selected: {visitToday},
          onSelectionChanged: (selection) => onChanged(selection.first),
        ),
        const SizedBox(height: 12),
        if (visitToday)
          _TodayNotice(todayName: todayName, canJoinToday: canJoinToday)
        else
          Text(
            'Elegí el día y el horario en que lo visitás cada semana.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: context.marilin.textMuted,
            ),
          ),
      ],
    );
  }
}

class _TodayNotice extends StatelessWidget {
  const _TodayNotice({required this.todayName, required this.canJoinToday});

  final String todayName;
  final bool? canJoinToday;

  @override
  Widget build(BuildContext context) {
    final joins = canJoinToday ?? true;
    final color = joins ? MarilinColors.brandBlue : MarilinColors.warning;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.marilin.soft(color.withValues(alpha: 0.10)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: context.marilin.soft(color.withValues(alpha: 0.30)),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            joins ? Icons.alt_route_rounded : Icons.info_outline_rounded,
            color: context.marilin.vivid(color),
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  joins
                      ? 'Lo sumamos a tu ruta de hoy, después de la última '
                            'parada visitada.'
                      : RouteVisitChoice.noRouteToday,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: context.marilin.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Queda con preferencia los $todayName desde la hora del '
                  'alta, por 3 horas.',
                  style: TextStyle(color: context.marilin.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
