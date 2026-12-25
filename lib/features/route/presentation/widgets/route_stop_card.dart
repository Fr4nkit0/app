import 'package:flutter/material.dart';
import 'package:app/core/widgets/customer_card.dart';
import 'package:app/features/customers/domain/models/customer_number.dart';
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
    return CustomerCard(
      name: stop.customer.name,
      nameSuffix: switch (stop.customer.number) {
        final number? => CustomerNumber.format(number),
        null => null,
      },
      address: _addressLabel(),
      onTap: onTap,
      order: stop.routeNumber,
      orderSemanticsLabel: switch (stop.routeNumber) {
        final number? => 'Parada $number',
        null => null,
      },
      badgeFallback: _buildIndicatorFallback(
        isDone: isDone,
        isRescheduled: isRescheduled || stop.isPendingReplacement,
        isAbsent: isRed,
      ),
      tone: isDone
          ? CustomerCardTone.done
          : isRed
          ? CustomerCardTone.alert
          : CustomerCardTone.neutral,
      mutedName: isDone || isAbsent,
      struckThrough: isDone,
      timeLabel: stop.timeLabel,
      isFirst: isFirst,
      isLast: isLast,
      labels: [
        AddressReferenceText(
          reference: stop.customer.addresses.firstOrNull?.visualReference,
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
      ],
      meta: [
        if (isNext) _buildPill('Próxima'),
        if (holdsRecords) _buildPill('Visita abierta'),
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
              color: context.marilin.vivid(MarilinColors.destructive),
            ),
          ),
      ],
    );
  }

  /// The status mark of a stop without a route number; one with a number
  /// shows it in the badge, colored by its status (S5).
  Widget _buildIndicatorFallback({
    required bool isDone,
    required bool isRescheduled,
    required bool isAbsent,
  }) {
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
}
