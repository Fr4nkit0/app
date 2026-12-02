import 'package:flutter/material.dart';

import 'package:app/core/utils/money_formatter.dart';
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
        'Tiene stock',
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
