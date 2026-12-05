import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';

/// The visual reference of an address ("Portón verde, frente a la plaza")
/// on its own line under the address, so a long street never truncates it
/// (S2). Renders nothing when [reference] is blank.
class AddressReferenceText extends StatelessWidget {
  const AddressReferenceText({
    super.key,
    required this.reference,
    this.fontSize = 13,
  });

  final String? reference;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final text = reference?.trim() ?? '';
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1, right: 4),
            child: Icon(
              Icons.place_outlined,
              size: fontSize + 1,
              color: context.marilin.textMuted,
            ),
          ),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: fontSize,
                fontStyle: FontStyle.italic,
                color: context.marilin.inkSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
