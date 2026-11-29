/// Why the driver ends a rental (S13, S16 c): a fixed list plus free text.
/// Whether the dispenser came back is asked apart.
enum RentalEndReason {
  stoppedPaying('Dejó de pagar'),
  moved('Se mudó'),

  /// Needs the driver's own text, which is what is sent.
  other('Otro');

  const RentalEndReason(this.label);

  /// What the driver picks and, except for [other], the reason sent.
  final String label;

  /// The reason sent to the server: the [label], or the trimmed
  /// [otherText] for [other]; null when [other] has no text.
  String? reasonText(String? otherText) {
    if (this != other) return label;
    final text = otherText?.trim() ?? '';
    return text.isEmpty ? null : text;
  }
}
