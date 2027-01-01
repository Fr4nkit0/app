import 'package:flutter/material.dart';

import 'marilin_motion.dart';

/// Press feedback shared by every Material button through the theme, so no
/// screen has to wrap its buttons (Material 3 Expressive shape morph):
///
/// - the label and icon squeeze slightly while pressed and spring back;
/// - filled, elevated and outlined buttons round their corners while pressed
///   (the [Material] behind the button animates the shape change).
///
/// A button that sets its own `shape` keeps it and only gets the squeeze.
/// Disabled buttons never enter the pressed state, so they stay still.
///
/// Known limits:
/// - Under reduced motion the squeeze is skipped, but the corner morph still
///   animates (ButtonStyle has no context; the OS reduce-motion setting makes
///   it near-instant on a device).
/// - Because the theme sets `iconButtonTheme.style`, a disabled [IconButton]
///   placed directly in a [ListTile] is no longer dimmed (ListTile forces a
///   state-less foreground color on that path). Give such a button its own
///   `style` with a disabled color if one is ever added.
abstract final class ButtonPressMotion {
  /// Corner radius of a button at rest.
  static const double restRadius = 12;

  /// Corner radius while pressed.
  static const double pressedRadius = 20;

  /// Scale of the label and icon while pressed.
  static const double contentScale = 0.94;

  static ButtonStyle _apply(ButtonStyle base, {required bool morph}) =>
      base.copyWith(
        animationDuration: MarilinMotion.short,
        foregroundBuilder: _squeeze,
        shape: morph ? _shape : null,
      );

  static final WidgetStateProperty<OutlinedBorder> _shape =
      WidgetStateProperty.resolveWith(
        (states) => RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            states.contains(WidgetState.pressed) ? pressedRadius : restRadius,
          ),
        ),
      );

  static Widget _squeeze(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) => ButtonPressContent(
    pressed: states.contains(WidgetState.pressed),
    child: child,
  );
}

/// The label/icon of a button, squeezed while [pressed] (none under reduced
/// motion). Public so tests can find it.
class ButtonPressContent extends StatelessWidget {
  const ButtonPressContent({super.key, required this.pressed, this.child});

  final bool pressed;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final squeeze = pressed && !MarilinMotion.reduced(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: squeeze ? ButtonPressMotion.contentScale : 1),
      duration: squeeze ? MarilinMotion.short : MarilinMotion.medium,
      curve: squeeze ? MarilinMotion.standard : MarilinMotion.spatial,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: child,
    );
  }
}

extension ButtonPressMotionStyle on ButtonStyle {
  /// This style with the press feedback; [morph] also animates the corners
  /// (from [ButtonPressMotion.restRadius] to [ButtonPressMotion.pressedRadius]).
  ButtonStyle pressMotion({bool morph = true}) =>
      ButtonPressMotion._apply(this, morph: morph);
}
