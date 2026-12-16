import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/widgets/product_glyph.dart';

void main() {
  group('ProductGlyph.resolve', () {
    test('the 20 L jug, by catalog code or by name', () {
      expect(ProductGlyph.resolve(code: 'BIDON_20L'), ProductGlyph.jugLarge);
      expect(ProductGlyph.resolve(label: 'Bidón 20L'), ProductGlyph.jugLarge);
    });

    test('the 12 L jug gets the small jug', () {
      expect(ProductGlyph.resolve(label: 'Bidón 12L'), ProductGlyph.jugSmall);
      expect(ProductGlyph.resolve(code: 'BIDON_12L'), ProductGlyph.jugSmall);
    });

    test('siphons, by code or by the soda in the name', () {
      expect(ProductGlyph.resolve(code: 'SIFON_2L'), ProductGlyph.siphon);
      expect(ProductGlyph.resolve(label: 'Sifón 1.2L'), ProductGlyph.siphon);
      expect(ProductGlyph.resolve(label: 'Soda 1.5L'), ProductGlyph.siphon);
    });

    test('the skeleton is the crate, even when its label says soda', () {
      expect(ProductGlyph.resolve(code: 'ESQUELETO'), ProductGlyph.crate);
      expect(
        ProductGlyph.resolve(label: 'Esqueleto para sifones de soda'),
        ProductGlyph.crate,
      );
    });

    test('the dispenser, and the rental that lends it', () {
      expect(
        ProductGlyph.resolve(label: 'Dispenser Frío y Calor'),
        ProductGlyph.dispenser,
      );
      expect(
        ProductGlyph.resolve(code: 'DISPENSER_FC', label: 'Alquiler'),
        ProductGlyph.rental,
      );
    });

    test('anything unknown keeps the water drop', () {
      expect(ProductGlyph.resolve(label: 'Hielo'), ProductGlyph.generic);
      expect(ProductGlyph.resolve(), ProductGlyph.generic);
    });
  });

  test('every glyph ships its SVG asset', () {
    for (final glyph in ProductGlyph.values) {
      expect(File(glyph.assetPath).existsSync(), isTrue, reason: glyph.name);
    }
  });

  testWidgets('ProductGlyphIcon draws the glyph asset at the given size', (
    tester,
  ) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: ProductGlyphIcon(
            ProductGlyph.crate,
            size: 14,
            color: Colors.blue,
          ),
        ),
      ),
    );

    final picture = tester.widget<SvgPicture>(find.byType(SvgPicture));
    final loader = picture.bytesLoader as SvgAssetLoader;
    expect(loader.assetName, 'assets/icons/products/crate.svg');
    expect(tester.getSize(find.byType(SvgPicture)), const Size(14, 14));
  });
}
