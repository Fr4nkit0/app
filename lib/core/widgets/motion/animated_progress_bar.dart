import 'package:flutter/material.dart';

import '../../theme/marilin_motion.dart';

/// Determinate progress bar whose value glides to each new value instead of
/// jumping (e.g. route progress after closing a stop).
class AnimatedProgressBar extends StatelessWidget {
  const AnimatedProgressBar({
    super.key,
    required this.value,
    this.minHeight = 6,
    this.color,
    this.backgroundColor,
    this.borderRadius = const BorderRadius.all(Radius.circular(999)),
    this.semanticsLabel,
  });

  /// Progress in 0..1; values outside are clamped.
  final double value;
  final double minHeight;
  final Color? color;
  final Color? backgroundColor;
  final BorderRadiusGeometry borderRadius;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value.clamp(0.0, 1.0)),
      duration: MarilinMotion.resolve(context, MarilinMotion.long),
      curve: MarilinMotion.enter,
      builder: (context, animated, _) => LinearProgressIndicator(
        value: animated,
        minHeight: minHeight,
        color: color,
        backgroundColor: backgroundColor,
        borderRadius: borderRadius,
        semanticsLabel: semanticsLabel,
      ),
    );
  }
}
