import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';

/// "En la ruta de hoy": marks a customer of "Sumar parada" that already has
/// a stop on today's route (S4). Sized like the Ruta card's labels.
class OnRouteTodayLabel extends StatelessWidget {
  const OnRouteTodayLabel({super.key});

  static const text = 'En la ruta de hoy';

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.route_rounded,
            size: 14,
            color: tokens.vivid(MarilinColors.brandBlue),
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: tokens.vivid(MarilinColors.brandBlue),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
