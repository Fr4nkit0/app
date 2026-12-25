import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/route/domain/models/route_stop.dart';

/// Marks a stop the driver added to today's route from the app (S5). Shows
/// nothing for a planned stop or a same-day reschedule, which keeps its own
/// reschedule label.
class StopAddedTodayLabel extends StatelessWidget {
  const StopAddedTodayLabel({
    super.key,
    required this.stop,
    this.fontSize = 12,
  });

  final RouteStop stop;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    if (!stop.addedByDriver || stop.isReplacement) {
      return const SizedBox.shrink();
    }
    // Green: apart from the orange cover and the blue requested/reschedule
    // marks.
    final color = context.marilin.vivid(MarilinColors.success);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.add_location_alt_rounded,
            size: fontSize + 2,
            color: color,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              'Sumada hoy',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
