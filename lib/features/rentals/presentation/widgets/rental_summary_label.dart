import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';

/// The one-line rental summary of a customer ("Alquiler · 3 bidones a
/// favor · debe $43.000", S16 a) on a stop card or the visit.
class RentalSummaryLabel extends StatelessWidget {
  const RentalSummaryLabel({super.key, required this.text, this.fontSize = 13});

  final String text;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.water_drop_outlined,
            size: fontSize + 2,
            color: MarilinColors.brandBlue,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w700,
                color: context.marilin.inkSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
