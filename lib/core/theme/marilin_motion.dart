import 'package:flutter/material.dart';

/// Motion tokens: every UI animation takes its duration and easing from here.
///
/// Based on Material 3 (Expressive) motion: short durations for small,
/// frequent feedback; emphasized easing (fast start, long settle) for things
/// entering the screen; a gentle overshoot for spatial, "springy" feedback.
/// The driver uses the app outdoors and in a hurry, so motion stays short and
/// never blocks input.
abstract final class MarilinMotion {
  // ── Durations ─────────────────────────────────────────────────────────────
  /// Press feedback, toggles, color/selection changes.
  static const Duration short = Duration(milliseconds: 150);

  /// Size/position changes inside a screen, expanding sections.
  static const Duration medium = Duration(milliseconds: 250);

  /// Elements entering or leaving the screen (toasts, sheets, lists).
  static const Duration long = Duration(milliseconds: 400);

  /// Delay between consecutive items of a staggered entrance.
  static const Duration stagger = Duration(milliseconds: 40);

  /// Items after this index enter together, so long lists never feel slow.
  static const int maxStaggeredItems = 8;

  // ── Easing ────────────────────────────────────────────────────────────────
  /// Default for changes that stay on screen.
  static const Curve standard = Easing.standard;

  /// Entering: decelerates into its resting place.
  static const Curve enter = Easing.emphasizedDecelerate;

  /// Leaving: accelerates out of the screen.
  static const Curve exit = Easing.emphasizedAccelerate;

  /// Spatial feedback with a small overshoot (springy settle).
  static const Curve spatial = Cubic(0.34, 1.3, 0.64, 1);

  // ── Micro-interactions ────────────────────────────────────────────────────
  /// Scale of a pressed interactive element.
  static const double pressedScale = 0.96;

  /// Scale of a lifted item while it is being dragged.
  static const double liftedScale = 1.03;

  /// Vertical travel (logical pixels) of an entering element.
  static const double enterOffset = 16;

  /// Whether the platform asked to reduce motion (accessibility setting).
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// [duration], or zero when the platform asked to reduce motion.
  static Duration resolve(BuildContext context, Duration duration) =>
      reduced(context) ? Duration.zero : duration;
}
