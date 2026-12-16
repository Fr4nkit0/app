import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/widgets/product_glyph.dart';
import 'package:app/features/inventory/domain/models/truck_skeletons.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/profile/models/truck_rental_stock.dart';

/// What is left on the truck right now: one row per product with its stock,
/// already discounted by the sales made on this phone, and the skeletons and
/// rental dispensers of today's route when it loaded or moved any.
class TruckLoadCard extends StatelessWidget {
  const TruckLoadCard({
    super.key,
    required this.products,
    this.skeletons,
    this.rentals = const [],
  });

  final List<Product> products;

  /// Shown only when the route has skeleton loads or movements.
  final TruckSkeletons? skeletons;

  /// The dispensers of each rental type (S16); one is shown only when the
  /// route has loads or movements of its type.
  final List<TruckRentalStock> rentals;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final skeletons = this.skeletons;
    final showsSkeletons = skeletons != null && skeletons.hasActivity;
    // A rental product never has truck stock: its row counts the rentals
    // still available, and its dispenser gets no row of its own.
    final rentalByProduct = <String, TruckRentalStock>{
      for (final rental in rentals)
        for (final productId in rental.productIds) productId: rental,
    };
    final listedProductIds = {for (final product in products) product.id};
    final shownRentals = [
      for (final rental in rentals)
        if (rental.truck.hasActivity &&
            !rental.productIds.any(listedProductIds.contains))
          rental,
    ];
    final rows = <Widget>[
      for (final product in products)
        _TruckLoadRow(
          key: ValueKey('truck-load-${product.id}'),
          product: product,
          available: rentalByProduct[product.id]?.truck.remaining,
        ),
      if (showsSkeletons)
        _ContainerRow(
          key: const ValueKey('truck-load-skeletons'),
          label: 'Esqueleto',
          truck: skeletons,
          glyph: ProductGlyph.crate,
        ),
      for (final rental in shownRentals)
        _ContainerRow(
          key: ValueKey('truck-load-rental-${rental.containerType}'),
          label: rental.label,
          truck: rental.truck,
          glyph: ProductGlyph.rental,
          caption: 'Alquileres disponibles',
        ),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.border),
      ),
      child: rows.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Todavía no hay carga. Sincronizá para traerla.',
                style: tokens.subtitle.copyWith(fontSize: 13),
              ),
            )
          : Column(
              children: [
                for (final (index, row) in rows.indexed) ...[
                  if (index > 0) Divider(height: 1, color: tokens.border),
                  row,
                ],
              ],
            ),
    );
  }
}

class _TruckLoadRow extends StatelessWidget {
  const _TruckLoadRow({super.key, required this.product, this.available});

  final Product product;

  /// Overrides the product's stock: the rentals left for a rental product.
  final int? available;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final available = this.available ?? product.available ?? 0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: tokens.brandBlue.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: ProductGlyphIcon(
              ProductGlyph.resolve(
                code: product.containerType,
                label: product.name,
              ),
              size: 22,
              color: tokens.brandBlue,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: tokens.ink,
                  ),
                ),
                if (product.unitLabel.isNotEmpty)
                  Text(
                    product.unitLabel,
                    style: tokens.subtitle.copyWith(fontSize: 12),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '$available',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: available < 0
                  ? tokens.destructive
                  : available > 0
                  ? tokens.ink
                  : tokens.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Containers of one type left on the truck (the skeletons, or a rental's
/// dispensers: the rentals still available), below what was loaded;
/// negative when more went out than was loaded.
class _ContainerRow extends StatelessWidget {
  const _ContainerRow({
    super.key,
    required this.label,
    required this.truck,
    required this.glyph,
    this.caption,
  });

  final String label;
  final ProductGlyph glyph;
  final TruckContainers truck;

  /// What the big number counts, under it; none for the skeletons.
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final remaining = truck.remaining;
    final caption = this.caption;
    final number = Text(
      '$remaining',
      style: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w900,
        color: remaining < 0
            ? tokens.destructive
            : remaining > 0
            ? tokens.ink
            : tokens.textMuted,
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: tokens.brandBlue.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: ProductGlyphIcon(glyph, size: 22, color: tokens.brandBlue),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: tokens.ink,
                  ),
                ),
                Text(
                  'Cargados: ${truck.loaded}',
                  style: tokens.subtitle.copyWith(fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (caption == null)
            number
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                number,
                Text(caption, style: tokens.subtitle.copyWith(fontSize: 12)),
              ],
            ),
        ],
      ),
    );
  }
}
