import 'package:flutter/material.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/products/domain/models/product.dart';

/// Warns the driver that the truck is running out of jugs (S7).
///
/// Shows every product of [products] in one line; the caller hides the
/// banner when the list is empty. Warning tone while units remain,
/// destructive once a product has none.
class LowStockBanner extends StatelessWidget {
  const LowStockBanner({super.key, required this.products});

  final List<Product> products;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final outOfStock = products.any((p) => (p.available ?? 0) <= 0);
    final tone = outOfStock ? tokens.destructive : tokens.warning;

    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: tone.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tone.withValues(alpha: 0.45)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.warning_amber_rounded, size: 22, color: tone),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Stock bajo en el camión: '
                '${products.map(_entry).join(', ')}',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: tokens.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// An oversold truck (negative stock) has none left as well.
  static String _entry(Product product) {
    final available = product.available ?? 0;
    final left = switch (available) {
      <= 0 => 'sin stock',
      1 => 'queda 1',
      _ => 'quedan $available',
    };
    return '${product.name} ($left)';
  }
}
