import 'package:flutter/material.dart';

/// Marilin brand logotype (wordmark + tagline), the same artwork used by the
/// web app and its PDF generator. Picks the dark-ink variant on dark themes.
///
/// Assets are PNG rasterizations (1x/2x/3x) of the web SVGs in
/// `marilin-web/public/images/brand/`, so no SVG runtime is needed.
class MarilinLogo extends StatelessWidget {
  const MarilinLogo({super.key, this.height = 96});

  static const lightAsset = 'assets/images/brand/marilin-logo.png';
  static const darkAsset = 'assets/images/brand/marilin-logo-dark.png';
  static const semanticLabel = 'Marilin · Soda y Agua Pura Natural de Mesa';

  final double height;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Image.asset(
      isDark ? darkAsset : lightAsset,
      height: height,
      fit: BoxFit.contain,
      semanticLabel: semanticLabel,
    );
  }
}
