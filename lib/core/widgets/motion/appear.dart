import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../theme/marilin_motion.dart';

/// Entrance animation: the child fades in while rising a few pixels.
///
/// Use [index] for staggered lists (each item starts [MarilinMotion.stagger]
/// after the previous one, capped at [MarilinMotion.maxStaggeredItems]).
/// It never blocks input and shows the child at once when motion is reduced
/// or [enabled] is false. Built on an [AnimationController] (no timers), so
/// widget tests may end at any frame.
class Appear extends StatefulWidget {
  const Appear({
    super.key,
    required this.child,
    this.index = 0,
    this.enabled = true,
    this.offset = MarilinMotion.enterOffset,
  });

  final Widget child;

  /// Position in a staggered group; 0 starts immediately.
  final int index;

  /// False renders the child in its final state (e.g. items recycled by
  /// scrolling that already appeared once).
  final bool enabled;

  /// Vertical travel in logical pixels; negative enters from above.
  final double offset;

  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _progress;

  @override
  void initState() {
    super.initState();
    final delay =
        MarilinMotion.stagger *
        math.min(widget.index, MarilinMotion.maxStaggeredItems);
    final total = delay + MarilinMotion.long;
    _controller = AnimationController(vsync: this, duration: total);
    _progress = CurvedAnimation(
      parent: _controller,
      curve: Interval(
        delay.inMicroseconds / total.inMicroseconds,
        1,
        curve: MarilinMotion.enter,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.isAnimating || _controller.isCompleted) return;
    if (!widget.enabled || MarilinMotion.reduced(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _progress,
      child: AnimatedBuilder(
        animation: _progress,
        builder: (context, child) => Transform.translate(
          offset: Offset(0, widget.offset * (1 - _progress.value)),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}
