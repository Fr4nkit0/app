import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_motion.dart';
import 'package:app/core/theme/marilin_tokens.dart';

/// The tile being dragged in a reorder list (Ruta's stops, a Carpetas
/// folder): it lifts off the list, growing slightly and casting a shadow,
/// with a springy settle, and lands back the same way on drop.
///
/// [child] is the tile as the list builds it, [tilePadding] the padding the
/// tile keeps around its rounded card, so the shadow hugs the card and not
/// the padded box. Under reduced motion the lift shows at once.
class LiftedDragProxy extends StatelessWidget {
  const LiftedDragProxy({
    super.key,
    required this.animation,
    required this.child,
    this.tilePadding = const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
  });

  /// The list's proxy animation: 0 at rest, 1 fully lifted.
  final Animation<double> animation;
  final Widget child;
  final EdgeInsetsGeometry tilePadding;
  final BorderRadius borderRadius;

  /// Shadow elevation of the fully lifted tile.
  static const double liftedElevation = 8;

  /// A [ReorderableListView.proxyDecorator] that lifts the dragged tile.
  static Widget decorate(
    Widget child,
    int index,
    Animation<double> animation,
  ) => LiftedDragProxy(animation: animation, child: child);

  @override
  Widget build(BuildContext context) {
    final reduced = MarilinMotion.reduced(context);
    final shadowColor = Theme.of(context).colorScheme.shadow;
    // The tiles' card color: an opaque shape casts the shadow behind the
    // opaque tile (a transparent occluder's shadow is unreliable on Impeller).
    final surface = context.marilin.surface;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, tile) {
        final lift = reduced
            ? 1.0
            : MarilinMotion.spatial.transform(animation.value);
        return Transform.scale(
          scale: lerpDouble(1, MarilinMotion.liftedScale, lift)!,
          child: Stack(
            children: [
              Positioned.fill(
                child: Padding(
                  padding: tilePadding,
                  child: PhysicalModel(
                    color: surface,
                    shadowColor: shadowColor,
                    elevation: (liftedElevation * lift).clamp(
                      0,
                      liftedElevation * 2,
                    ),
                    borderRadius: borderRadius,
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
              tile!,
            ],
          ),
        );
      },
      // The proxy lives in the overlay: a transparent Material gives the
      // tile its text styles and ink.
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}
