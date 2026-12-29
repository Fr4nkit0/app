import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';

/// The customer profile's main action (S3): "Visitar ahora" adds the
/// customer to today's route; "Ir a su visita" opens the stop it already
/// has there.
class VisitNowButton extends StatelessWidget {
  const VisitNowButton({
    super.key,
    required this.hasStopToday,
    required this.onPressed,
  });

  /// Whether the customer already has a stop on today's route.
  final bool hasStopToday;

  /// Null while a tap is being handled: the button is disabled.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: MarilinColors.brandBlue,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(52),
      ),
      icon: Icon(
        hasStopToday ? Icons.arrow_forward_rounded : Icons.add_location_alt,
      ),
      label: Text(
        hasStopToday ? 'Ir a su visita' : 'Visitar ahora',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    );
  }
}
