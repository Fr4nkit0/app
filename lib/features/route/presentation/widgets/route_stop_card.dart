import 'package:flutter/material.dart';
import 'package:app/features/customers/presentation/widgets/customer_name_text.dart';
import 'package:app/core/utils/address_formatter.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/widgets/address_reference_text.dart';
import 'package:app/features/route/presentation/widgets/stop_cover_label.dart';
import 'package:app/features/route/presentation/widgets/stop_requested_label.dart';
import 'package:app/features/route/presentation/widgets/stop_added_today_label.dart';
import 'package:app/features/route/presentation/widgets/stop_reschedule_label.dart';
import 'package:app/features/rentals/presentation/widgets/rental_summary_label.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/presentation/widgets/sync_badge_container.dart';
import 'package:app/features/visits/presentation/visit_outcome_display.dart';

class RouteStopCard extends StatelessWidget {
  const RouteStopCard({
    super.key,
    required this.stop,
    required this.onTap,
    this.isFirst = false,
    this.isLast = false,
    this.isNext = false,
    this.holdsRecords = false,
    this.rentalSummary,
  });

  final RouteStop stop;
  final VoidCallback onTap;
  final bool isFirst;
  final bool isLast;

  /// Marks the stop shown in the next-stop hero with a small pill.
  final bool isNext;

  /// The stop's visit is open and holds records in the sync queue.
  final bool holdsRecords;

  /// The customer's rental summary, which carries the debt too; null for a
  /// customer without an active rental.
  final String? rentalSummary;

  /// The plain debt shows only when the rental summary does not carry it.
  bool get _showsDebt => rentalSummary == null && stop.customer.debtAmount > 0;

  @override
  Widget build(BuildContext context) {
    final isDone = stop.status == StopStatus.done;
    final isRescheduled = stop.status == StopStatus.rescheduled;
    // A rescheduled stop is closed without a delivery, like an absent one.
    final isAbsent = stop.status == StopStatus.absent || isRescheduled;
    // A reschedule still to attend shows red in its place, but stays open
    // work: its name and badge are those of a pending stop (S2).
    final isRed = isAbsent || stop.isPendingReplacement;
    final visit = stop.visit;
    final visitLine = visit == null || stop.status == StopStatus.pending
        ? null
        : visitSummaryLine(visit);
    final timeLabel = stop.timeLabel;
    final hasMetaRow =
        timeLabel != null ||
        isNext ||
        holdsRecords ||
        isDone ||
        isAbsent ||
        _showsDebt;

    // Timeline color coding
    final Color timelineColor = isDone
        ? context.marilin.vivid(MarilinColors.success) // Green
        : isRed
        ? context.marilin.vivid(MarilinColors.destructive) // Red
        : context.marilin.lineStrong; // Gray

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
        // Stop row content
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Timeline Status Indicator
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: context.marilin.surface,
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
                          ? context.marilin.vivid(MarilinColors.success)
                          : isRed
                          ? context.marilin.vivid(MarilinColors.destructive)
                          : MarilinColors.brandBlue,
                      width: 2.5,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: _buildIndicatorContent(
                    context,
                    isDone: isDone,
                    isRescheduled: isRescheduled || stop.isPendingReplacement,
                    isAbsent: isRed,
                  ),
                ),
              ),
              const SizedBox(width: 12),

              // 2. The Stop Card itself
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: context.marilin.surface,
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
                          ? context.marilin.soft(
                              MarilinColors.success.withValues(alpha: 0.12),
                            )
                          : isRed
                          ? context.marilin.soft(
                              MarilinColors.destructive.withValues(alpha: 0.12),
                            )
                          : context.marilin.fill,
                      width: 1.5,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: onTap,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CustomerNameText(
                                name: stop.customer.name,
                                number: stop.customer.number,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: isDone || isAbsent
                                      ? context.marilin.inkHint
                                      : context.marilin.ink,
                                  decoration: isDone
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _addressLabel(),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: context.marilin.textMuted,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              AddressReferenceText(
                                reference: stop
                                    .customer
                                    .addresses
                                    .firstOrNull
                                    ?.visualReference,
                              ),
                              StopCoverLabel(stop: stop),
                              StopRequestedLabel(stop: stop),
                              StopRescheduleLabel(stop: stop),
                              StopAddedTodayLabel(stop: stop),
                              if (rentalSummary case final summary?)
                                RentalSummaryLabel(text: summary),
                              if (visitLine != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  visitLine,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: context.marilin.inkSecondary,
                                  ),
                                ),
                              ],
                              if (hasMetaRow) ...[
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (timeLabel != null)
                                      _buildTimeBubble(
                                        context,
                                        timeLabel,
                                        isDone: isDone,
                                        isAbsent: isRed,
                                      ),
                                    if (isNext) _buildPill('Próxima'),
                                    if (holdsRecords)
                                      _buildPill('Visita abierta'),
                                    if (isDone || isAbsent)
                                      SyncBadgeContainer(
                                        entity: PendingEntity.routeStop,
                                        entityId: stop.id,
                                      ),
                                    if (_showsDebt)
                                      Text(
                                        'Debe ${formatMoney(stop.customer.debtAmount)}',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: context.marilin.vivid(
                                            MarilinColors.destructive,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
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

  /// The route number when the stop has one, colored by its status, so a
  /// visited stop keeps the reference to its place in the route (S5);
  /// otherwise the status mark.
  Widget _buildIndicatorContent(
    BuildContext context, {
    required bool isDone,
    required bool isRescheduled,
    required bool isAbsent,
  }) {
    final routeNumber = stop.routeNumber;
    if (routeNumber != null) {
      return Semantics(
        label: 'Parada $routeNumber',
        excludeSemantics: true,
        child: Text(
          '$routeNumber',
          maxLines: 1,
          style: TextStyle(
            fontSize: routeNumber >= 100 ? 11 : 13,
            fontWeight: FontWeight.w800,
            color: isDone
                ? context.marilin.vivid(MarilinColors.success)
                : isAbsent
                ? context.marilin.vivid(MarilinColors.destructive)
                : MarilinColors.brandBlue,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      );
    }
    if (isDone) {
      return const Icon(
        Icons.check_rounded,
        size: 16,
        color: MarilinColors.success,
      );
    }
    if (isRescheduled) {
      return const Icon(
        Icons.event_repeat_rounded,
        size: 16,
        color: MarilinColors.destructive,
      );
    }
    if (isAbsent) {
      return const Icon(
        Icons.close_rounded,
        size: 16,
        color: MarilinColors.destructive,
      );
    }
    return Container(
      width: 8,
      height: 8,
      decoration: const BoxDecoration(
        color: MarilinColors.brandBlue,
        shape: BoxShape.circle,
      ),
    );
  }

  String _addressLabel() {
    if (stop.customer.addresses.isEmpty) return 'Sin dirección';
    final address = stop.customer.addresses.first;
    return AddressFormatter.format(
      street: address.street,
      neighborhood: address.neighborhood,
      floor: address.floor,
      apartment: address.apartment,
    );
  }

  Widget _buildPill(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: MarilinColors.brandBlue.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: MarilinColors.brandBlue,
        ),
      ),
    );
  }

  Widget _buildTimeBubble(
    BuildContext context,
    String label, {
    required bool isDone,
    required bool isAbsent,
  }) {
    final color = isDone
        ? context.marilin.inkHint
        : isAbsent
        ? context.marilin.vivid(MarilinColors.destructive)
        : MarilinColors.brandBlue;
    final bg = isDone
        ? context.marilin.fill
        : isAbsent
        ? MarilinColors.destructive.withValues(alpha: 0.12)
        : MarilinColors.brandBlue.withValues(alpha: 0.08);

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
