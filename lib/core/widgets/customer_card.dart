import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';

/// The status color of a [CustomerCard]'s rail, badge, border and time.
enum CustomerCardTone {
  /// Open work, or a customer with no status (blue badge, gray rail).
  neutral,

  /// Visited (green).
  done,

  /// Closed without a delivery, or a reschedule to attend (red).
  alert,
}

/// A customer as a card on a timeline: a rail with its [order] in a round
/// badge, then a card with the name, the address, extra [labels], the time
/// window bubble with [meta] next to it, and an optional [trailing] slot.
///
/// Shared by the Ruta day list and the Carpetas folders (S11): data
/// agnostic, it only gets plain values, widget slots and callbacks.
class CustomerCard extends StatelessWidget {
  const CustomerCard({
    super.key,
    required this.name,
    required this.address,
    required this.onTap,
    this.nameSuffix,
    this.order,
    this.orderSemanticsLabel,
    this.badgeFallback,
    this.tone = CustomerCardTone.neutral,
    this.mutedName = false,
    this.struckThrough = false,
    this.timeLabel,
    this.labels = const [],
    this.meta = const [],
    this.trailing,
    this.isFirst = false,
    this.isLast = false,
  });

  final String name;

  /// Smaller and muted after the name, e.g. the customer number "#128".
  final String? nameSuffix;

  /// The one address line, already formatted.
  final String address;

  final VoidCallback onTap;

  /// The place in the list, shown in the rail badge.
  final int? order;

  /// What a screen reader says for [order]; the number itself by default.
  final String? orderSemanticsLabel;

  /// The badge content when there is no [order].
  final Widget? badgeFallback;

  final CustomerCardTone tone;

  /// Grays the name out.
  final bool mutedName;

  /// Strikes the name through.
  final bool struckThrough;

  /// The time window or hour, as a bubble before [meta].
  final String? timeLabel;

  /// Widgets right under the address, in order.
  final List<Widget> labels;

  /// Widgets next to the time bubble.
  final List<Widget> meta;

  /// A widget at the card's end, e.g. shortcut buttons; its own taps do not
  /// reach [onTap].
  final Widget? trailing;

  /// The rail line starts at the badge on the first card and ends there on
  /// the last one.
  final bool isFirst;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final isDone = tone == CustomerCardTone.done;
    final isAlert = tone == CustomerCardTone.alert;
    final timeLabel = this.timeLabel;
    final hasMetaRow = timeLabel != null || meta.isNotEmpty;

    final Color timelineColor = isDone
        ? tokens.vivid(MarilinColors.success)
        : isAlert
        ? tokens.vivid(MarilinColors.destructive)
        : tokens.lineStrong;

    final nameStyle = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w700,
      color: mutedName ? tokens.inkHint : tokens.ink,
      decoration: struckThrough ? TextDecoration.lineThrough : null,
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            text: name,
            style: nameStyle,
            children: [
              if (nameSuffix case final suffix?)
                TextSpan(
                  text: '  $suffix',
                  style: TextStyle(
                    fontSize: nameStyle.fontSize! * 0.8,
                    fontWeight: FontWeight.w600,
                    color: tokens.textMuted,
                    decoration: TextDecoration.none,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        Text(
          address,
          style: TextStyle(fontSize: 13, color: tokens.textMuted),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        ...labels,
        if (hasMetaRow) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (timeLabel != null) _buildTimeBubble(context, timeLabel),
              ...meta,
            ],
          ),
        ],
      ],
    );

    final trailing = this.trailing;
    return Stack(
      children: [
        // Gapless timeline connector line
        Positioned(
          left: 32,
          top: isFirst ? 28 : 0,
          bottom: isLast ? 28 : 0,
          child: Container(
            width: 2.5,
            color: timelineColor.withValues(alpha: 0.4),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: tokens.surface,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                    border: Border.all(
                      color: isDone
                          ? tokens.vivid(MarilinColors.success)
                          : isAlert
                          ? tokens.vivid(MarilinColors.destructive)
                          : MarilinColors.brandBlue,
                      width: 2.5,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: _buildBadgeContent(context),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: tokens.surface,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.02),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                    border: Border.all(
                      color: isDone
                          ? tokens.soft(
                              MarilinColors.success.withValues(alpha: 0.12),
                            )
                          : isAlert
                          ? tokens.soft(
                              MarilinColors.destructive.withValues(alpha: 0.12),
                            )
                          : tokens.fill,
                      width: 1.5,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: onTap,
                        child: trailing == null
                            ? Padding(
                                padding: const EdgeInsets.all(14),
                                child: content,
                              )
                            : Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  14,
                                  4,
                                  14,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(child: content),
                                    trailing,
                                  ],
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// The [order] colored by the tone, or the [badgeFallback].
  Widget _buildBadgeContent(BuildContext context) {
    final order = this.order;
    if (order == null) return badgeFallback ?? const SizedBox.shrink();
    return Semantics(
      label: orderSemanticsLabel ?? '$order',
      excludeSemantics: true,
      child: Text(
        '$order',
        maxLines: 1,
        style: TextStyle(
          fontSize: order >= 100 ? 11 : 13,
          fontWeight: FontWeight.w800,
          color: switch (tone) {
            CustomerCardTone.done => context.marilin.vivid(
              MarilinColors.success,
            ),
            CustomerCardTone.alert => context.marilin.vivid(
              MarilinColors.destructive,
            ),
            CustomerCardTone.neutral => MarilinColors.brandBlue,
          },
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  Widget _buildTimeBubble(BuildContext context, String label) {
    final tokens = context.marilin;
    final (color, bg) = switch (tone) {
      CustomerCardTone.done => (tokens.inkHint, tokens.fill),
      CustomerCardTone.alert => (
        tokens.vivid(MarilinColors.destructive),
        MarilinColors.destructive.withValues(alpha: 0.12),
      ),
      CustomerCardTone.neutral => (
        MarilinColors.brandBlue,
        MarilinColors.brandBlue.withValues(alpha: 0.08),
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
