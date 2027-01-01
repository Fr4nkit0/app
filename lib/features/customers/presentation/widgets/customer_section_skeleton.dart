import 'package:flutter/material.dart';

import 'package:app/core/widgets/motion/loading_skeleton.dart';

/// Loading placeholder for a section of the customer profile (history,
/// addresses, preferences, agreements): a few card-shaped rows that take
/// their natural height, so it fits inside the profile's scroll view.
class CustomerSectionSkeleton extends StatelessWidget {
  const CustomerSectionSkeleton({
    super.key,
    this.rows = 3,
    this.padding = const EdgeInsets.symmetric(vertical: 8),
  });

  final int rows;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return LoadingSkeleton(
      child: Padding(
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < rows; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              const SkeletonRow(),
            ],
          ],
        ),
      ),
    );
  }
}
