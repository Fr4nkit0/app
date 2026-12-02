import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';

/// [text] with [suggestion] added: the suggestion alone when [text] is
/// blank, else appended after ". " (or after a space when [text] already
/// ends with a period).
String appendSuggestion(String text, String suggestion) {
  final current = text.trimRight();
  if (current.trim().isEmpty) return suggestion;
  return current.endsWith('.')
      ? '$current $suggestion'
      : '$current. $suggestion';
}

/// Tappable quick texts for a free-text field. Tapping one emits it on
/// [onSelected]; the caller decides how it lands in the field (see
/// [appendSuggestion] and [SuggestionChips.applyTo]). Nothing is shown when
/// [suggestions] is empty.
class SuggestionChips extends StatelessWidget {
  const SuggestionChips({
    super.key,
    required this.suggestions,
    required this.onSelected,
  });

  final List<String> suggestions;

  /// Null disables every chip (e.g. while saving).
  final ValueChanged<String>? onSelected;

  /// Appends [suggestion] to [controller] and leaves the cursor at the end,
  /// so the driver can keep editing.
  static void applyTo(TextEditingController controller, String suggestion) {
    final text = appendSuggestion(controller.text, suggestion);
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (suggestions.isEmpty) return const SizedBox.shrink();
    final onSelected = this.onSelected;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final suggestion in suggestions)
          ActionChip(
            label: Text(suggestion),
            onPressed: onSelected == null ? null : () => onSelected(suggestion),
            labelStyle: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: context.marilin.vivid(MarilinColors.brandBlue),
            ),
            backgroundColor: context.marilin.soft(
              MarilinColors.brandBlue.withValues(alpha: 0.08),
            ),
            side: BorderSide.none,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            materialTapTargetSize: MaterialTapTargetSize.padded,
          ),
      ],
    );
  }
}
