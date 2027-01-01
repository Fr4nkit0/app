import 'package:flutter/material.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/widgets/motion/animated_progress_bar.dart';

/// One-line summary of the day's progress with a thin bar below it; the bar
/// glides to each new value (e.g. after closing a stop).
class RouteProgressLine extends StatelessWidget {
  const RouteProgressLine({super.key, required this.done, required this.total});

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final pending = total - done;
    final progress = total == 0 ? 0.0 : done / total;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$done de $total paradas · $pending ${pending == 1 ? 'pendiente' : 'pendientes'}',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: context.marilin.ink,
          ),
        ),
        const SizedBox(height: 8),
        AnimatedProgressBar(
          value: progress,
          minHeight: 8,
          color: MarilinColors.brandBlue,
          backgroundColor: context.marilin.border,
          borderRadius: BorderRadius.circular(6),
        ),
      ],
    );
  }
}
