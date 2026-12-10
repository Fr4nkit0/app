import 'package:flutter/material.dart';

import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/history/domain/previous_visit.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/visits/domain/models/visit_outcome.dart';
import 'package:app/features/visits/domain/models/visit_summary.dart';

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

/// How a previous visit ended, in a word (S6): "Con venta", "Entrega de
/// alquiler", "Reprogramada", or the outcome as the catalog names it
/// ("Ausente", "Sin pedido"); "Visitada" when it has none.
String previousVisitOutcomeLabel(PreviousVisit visit) {
  if (visit.hasSales) return 'Con venta';
  if (visit.purchases.isNotEmpty) return 'Entrega de alquiler';
  if (visit.outcomeTriggersReschedule || visit.outcomeCode == 'reschedule') {
    return 'Reprogramada';
  }
  return visit.outcomeName ?? 'Visitada';
}

/// Icon for how a previous visit ended: a bag for a sale or rental
/// delivery, otherwise the icon of its outcome.
IconData previousVisitOutcomeIcon(PreviousVisit visit) {
  if (visit.purchases.isNotEmpty) return Icons.shopping_bag_outlined;
  return visitOutcomeIcon(
    VisitOutcome(
      id: 0,
      code: visit.outcomeCode,
      name: visit.outcomeName ?? '',
      triggersReschedule: visit.outcomeTriggersReschedule,
    ),
  );
}
