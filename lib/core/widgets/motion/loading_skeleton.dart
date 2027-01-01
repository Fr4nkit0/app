import 'package:flutter/material.dart';
import 'package:skeletonizer/skeletonizer.dart';

import '../../theme/marilin_motion.dart';

/// Loading placeholder that mirrors the shape of the content to come.
///
/// Wraps [child] (real widgets fed with placeholder data, or [Bone]s) in a
/// [Skeletonizer] that shimmers with theme colors, or stays still when the
/// platform asked to reduce motion. Announced to screen readers as "Cargando".
class LoadingSkeleton extends StatelessWidget {
  const LoadingSkeleton({super.key, required this.child, this.enabled = true});

  final Widget child;

  /// False renders [child] as real content (lets a screen keep one tree for
  /// both the loading and the loaded state).
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final PaintingEffect effect = MarilinMotion.reduced(context)
        ? SolidColorEffect(color: scheme.surfaceContainerHighest)
        : ShimmerEffect(
            baseColor: scheme.surfaceContainerHighest,
            highlightColor: scheme.surfaceContainerLow,
            // A looping ambient sweep, not a transition: slower than any
            // motion token on purpose, and off under reduced motion above.
            duration: const Duration(milliseconds: 1400),
          );
    final skeleton = Skeletonizer(
      enabled: enabled,
      effect: effect,
      child: child,
    );
    if (!enabled) return skeleton;
    return Semantics(
      label: 'Cargando',
      liveRegion: true,
      child: ExcludeSemantics(child: skeleton),
    );
  }
}

/// Generic list placeholder: [rows] card-shaped rows with an avatar, a title
/// and a subtitle. For screens whose loading state is a list.
class SkeletonListPlaceholder extends StatelessWidget {
  const SkeletonListPlaceholder({
    super.key,
    this.rows = 6,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
  });

  final int rows;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return LoadingSkeleton(
      child: ListView.separated(
        padding: padding,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: rows,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, _) => const SkeletonRow(),
      ),
    );
  }
}

/// One placeholder row: avatar, title and subtitle inside a card.
class SkeletonRow extends StatelessWidget {
  const SkeletonRow({super.key});

  @override
  Widget build(BuildContext context) {
    return const Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: EdgeInsets.all(14),
        child: Row(
          children: [
            Bone.circle(size: 40),
            SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Bone.text(words: 3),
                  SizedBox(height: 8),
                  Bone.text(words: 5, fontSize: 12),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
