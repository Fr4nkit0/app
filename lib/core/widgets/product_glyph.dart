import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// The drawing that stands for a product or a returnable container.
///
/// The server catalog carries no icon, so the glyph is read from the
/// catalog code and the name the driver sees. Each value points to a
/// single-color SVG under `assets/icons/products/`, tinted when drawn.
enum ProductGlyph {
  jugLarge('jug_large'),
  jugSmall('jug_small'),
  siphon('siphon'),
  crate('crate'),
  dispenser('dispenser'),
  rental('rental'),
  generic('generic');

  const ProductGlyph(this._file);

  final String _file;

  String get assetPath => 'assets/icons/products/$_file.svg';

  /// Picks the glyph from a catalog [code] and a [label] (product name or
  /// container label); unknown products keep the water drop.
  ///
  /// The order matters: a rental lends a dispenser ("Alquiler" over code
  /// `DISPENSER_*`) and the skeleton's label may mention soda.
  static ProductGlyph resolve({String? code, String? label}) {
    final text = _normalize('${code ?? ''} ${label ?? ''}');
    if (text.contains('alquiler')) return rental;
    if (text.contains('esqueleto')) return crate;
    if (text.contains('sifon') || text.contains('soda')) return siphon;
    if (text.contains('dispenser')) return dispenser;
    if (text.contains('bidon')) {
      return RegExp(r'(^|[^0-9])12').hasMatch(text) ? jugSmall : jugLarge;
    }
    return generic;
  }

  static String _normalize(String value) {
    const accents = {'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u'};
    final lower = value.toLowerCase();
    final buffer = StringBuffer();
    for (final rune in lower.runes) {
      final char = String.fromCharCode(rune);
      buffer.write(accents[char] ?? char);
    }
    return buffer.toString();
  }
}

/// Draws a [ProductGlyph] in [color], sized like an [Icon] of [size].
class ProductGlyphIcon extends StatelessWidget {
  const ProductGlyphIcon(
    this.glyph, {
    super.key,
    this.size = 24,
    required this.color,
  });

  final ProductGlyph glyph;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      glyph.assetPath,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      excludeFromSemantics: true,
    );
  }
}
