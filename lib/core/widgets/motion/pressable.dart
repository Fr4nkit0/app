import 'package:flutter/widgets.dart';

import '../../theme/marilin_motion.dart';

/// Press micro-interaction: the child shrinks slightly while a pointer is
/// down and springs back on release.
///
/// It only listens to pointers, so the child keeps handling its own gestures
/// (taps, ink splashes, semantics). Disabled under reduced motion.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.scale = MarilinMotion.pressedScale,
  });

  final Widget child;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MarilinMotion.reduced(context);
    return Listener(
      onPointerDown: reduced ? null : (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed && !reduced ? widget.scale : 1,
        duration: _pressed ? MarilinMotion.short : MarilinMotion.medium,
        curve: _pressed ? MarilinMotion.standard : MarilinMotion.spatial,
        child: widget.child,
      ),
    );
  }
}
