import 'package:flutter/material.dart';

import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/history/domain/models/reschedule_target.dart';
import 'package:app/features/history/domain/previous_visit.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/visits/domain/models/visit_outcome.dart';
import 'package:app/features/visits/domain/models/visit_summary.dart';
import 'package:app/features/visits/presentation/reschedule_day_format.dart';

/// Icon for an outcome, picked by its server code; unknown codes fall back on
/// whether the outcome reschedules the stop.
IconData visitOutcomeIcon(VisitOutcome outcome) {
  switch (outcome.code) {
    case 'absent':
      return Icons.person_off_outlined;
    case 'refused':
      return Icons.block_flipped;
    case 'reschedule':
      return Icons.calendar_today_outlined;
  }
  return outcome.triggersReschedule
      ? Icons.calendar_today_outlined
      : Icons.check_circle_outline;
}

/// Quick notes offered for the visit notes, by the outcome's server code
/// (S1); none for no outcome or an unknown code.
List<String> visitNoteSuggestions(VisitOutcome? outcome) =>
    switch (outcome?.code) {
      'absent' => const ['No atendió', 'Timbre sin respuesta', 'Local cerrado'],
      'refused' => const [
        'Tiene agua',
        'No necesita esta semana',
        'Sin dinero hoy',
      ],
      'reschedule' => const ['Pidió que pase más tarde', 'Pidió otro día'],
      _ => const [],
    };

/// An absent customer cannot have returned containers or paid, and a visit
/// with payments cannot be rescheduled. A visit with returns can still be
/// rescheduled, only to another day (S2): see
/// [isRescheduleTodayAllowed].
bool isVisitOutcomeEnabled(
  VisitOutcome outcome, {
  required bool hasReturns,
  required bool hasPayments,
}) {
  if (outcome.code == 'absent') return !hasReturns && !hasPayments;
  if (outcome.triggersReschedule) return !hasPayments;
  return true;
}

/// Whether a reschedule may add a stop later today: not after a container
/// return, which already settled today's visit (S2).
bool isRescheduleTodayAllowed({required bool hasReturns}) => !hasReturns;

/// The rental deliveries of a visit, without an amount: "Entrega de
/// alquiler" or "2 entregas de alquiler" (S8). Null when there are none.
String? rentalDeliveriesLabel(VisitSummary visit) =>
    switch (visit.rentalDeliveries) {
      <= 0 => null,
      1 => 'Entrega de alquiler',
      final count => '$count entregas de alquiler',
    };

/// One line with how a visit ended and its amounts, e.g. "Venta $5.700 ·
/// Efectivo", "Entrega de alquiler" or "No quiso · Cobró $2.000 · Devolvió
/// 3". A reschedule is left to the reschedule label, which names the new
/// time. Null when there is nothing to show.
String? visitSummaryLine(VisitSummary visit) {
  final outcome = visit.outcome;
  final rentals = rentalDeliveriesLabel(visit);
  final parts = [
    if (visit.hasSales) ...[
      'Venta ${formatMoney(visit.salesTotal)}',
      for (final method in visit.saleMethods) method.label,
    ],
    ?rentals,
    if (!visit.hasDeliveries && outcome != null && !outcome.triggersReschedule)
      outcome.name,
    if (visit.collected > 0) 'Cobró ${formatMoney(visit.collected)}',
    if (visit.returned > 0) 'Devolvió ${visit.returned}',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// [time] as "HH:mm".
String formatClockTime(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:'
    '${time.minute.toString().padLeft(2, '0')}';

/// A state of a visit without a sale that the customer profile makes stand
/// out (field-test-7 S1), in the Historial and in the Visita tab alike.
enum VisitStatus {
  absent('Ausente', Icons.person_off_outlined),
  rescheduled('Reprogramada', Icons.event_repeat_rounded);

  const VisitStatus(this.label, this.icon);

  /// The state as both tabs name it: "Reprogramada", never the catalog's
  /// infinitive "Reprogramar".
  final String label;
  final IconData icon;
}

/// The state of a visit with the outcome [code] that stands out, or null
/// for any other outcome (it keeps today's look).
VisitStatus? visitStatusOf({String? code, bool triggersReschedule = false}) {
  if (code == 'absent') return VisitStatus.absent;
  if (triggersReschedule || code == 'reschedule') {
    return VisitStatus.rescheduled;
  }
  return null;
}

/// [status] as its chip reads it; a reschedule with a known target names it
/// (field-test-7 S2), e.g. "Reprogramada → Jue 26/12 10:00".
String visitStatusText(VisitStatus status, {RescheduleTarget? to}) {
  if (status != VisitStatus.rescheduled || to == null) return status.label;
  return '${status.label} → ${formatRescheduleTarget(to)}';
}

/// Where a visit was moved to, e.g. "Jue 26/12 10:00", or "Jue 26/12"
/// without a time.
String formatRescheduleTarget(RescheduleTarget to) {
  final day = formatShortWeekdayDate(to.at);
  return to.hasTime ? '$day ${formatClockTime(to.at)}' : day;
}

/// The state of [visit] that stands out (field-test-7 S1): none when a sale
/// or a rental delivery was made at it, which keeps today's look.
VisitStatus? previousVisitStatus(PreviousVisit visit) {
  if (visit.purchases.isNotEmpty) return null;
  return visitStatusOf(
    code: visit.outcomeCode,
    triggersReschedule: visit.outcomeTriggersReschedule,
  );
}

/// How a previous visit ended, in a word (S6): "Con venta", "Entrega de
/// alquiler", "Reprogramada", "Ausente", or the outcome as the catalog
/// names it ("Sin pedido"); "Visitada" when it has none.
String previousVisitOutcomeLabel(PreviousVisit visit) {
  if (visit.hasSales) return 'Con venta';
  if (visit.purchases.isNotEmpty) return 'Entrega de alquiler';
  if (previousVisitStatus(visit) case final status?) return status.label;
  return visit.outcomeName ?? 'Visitada';
}

/// Icon for how a previous visit ended: a bag for a sale or rental
/// delivery, the icon of its state when it stands out, otherwise the icon
/// of its outcome.
IconData previousVisitOutcomeIcon(PreviousVisit visit) {
  if (visit.purchases.isNotEmpty) return Icons.shopping_bag_outlined;
  if (previousVisitStatus(visit) case final status?) return status.icon;
  return visitOutcomeIcon(
    VisitOutcome(
      id: 0,
      code: visit.outcomeCode,
      name: visit.outcomeName ?? '',
      triggersReschedule: visit.outcomeTriggersReschedule,
    ),
  );
}
