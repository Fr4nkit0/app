import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/rentals/presentation/providers/rental_delivery_providers.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/sales/presentation/providers/sale_repository_provider.dart';
import 'package:app/features/visits/domain/models/visit_outcome.dart';
import 'package:app/features/visits/domain/models/visit_type.dart';
import 'package:app/features/visits/domain/reschedule_time.dart';
import 'package:app/features/visits/presentation/providers/complete_visit_usecase_provider.dart';
import 'package:app/features/visits/presentation/visit_outcome_display.dart';

const _unset = Object();

/// What the driver chose at a stop and what was already recorded there.
@immutable
class VisitSessionState {
  const VisitSessionState({
    this.isSaleSelected = false,
    this.selectedOutcome,
    this.rescheduleTime,
    this.rescheduleError,
    this.rescheduleDay,
    this.rescheduleDayError,
    this.isClosing = false,
    this.hasSales = false,
    this.hasReturns = false,
    this.hasPayments = false,
    this.hasRentalDeliveries = false,
  });

  /// The driver picked "sale" instead of a visit without sale.
  final bool isSaleSelected;

  /// Why the visit ends without a sale; null until the driver picks one.
  final VisitOutcome? selectedOutcome;

  /// The time of the new stop when rescheduling: optional, and later today
  /// when given for today (field-test-6 S4); any time for another
  /// [rescheduleDay].
  final TimeOfDay? rescheduleTime;

  /// Why [rescheduleTime] is not allowed, shown on the time field.
  final RescheduleTimeError? rescheduleError;

  /// The other day the stop is rescheduled to, as a date; null for today.
  final DateTime? rescheduleDay;

  /// Why [rescheduleDay] is not allowed, shown under the day choice.
  final RescheduleDayError? rescheduleDayError;

  /// The close is being saved.
  final bool isClosing;

  final bool hasSales;
  final bool hasReturns;
  final bool hasPayments;

  /// A rental delivery that still counts was made in the visit (S8).
  final bool hasRentalDeliveries;

  /// Something was delivered: a sale or a rental delivery. The visit then
  /// closes with it, without an outcome, like a sale visit.
  bool get hasDeliveries => hasSales || hasRentalDeliveries;

  bool get isRescheduleSelected => selectedOutcome?.triggersReschedule ?? false;

  /// A reschedule may go later today; after a return only to another day.
  bool get allowsRescheduleToday =>
      isRescheduleTodayAllowed(hasReturns: hasReturns);

  bool isOutcomeEnabled(VisitOutcome outcome) => isVisitOutcomeEnabled(
    outcome,
    hasReturns: hasReturns,
    hasPayments: hasPayments,
  );

  /// The primary action opens the sale flow instead of closing the visit.
  bool get startsSale => !hasDeliveries && isSaleSelected;

  /// A visit closes with its deliveries or, without them, with an outcome.
  bool get canClose => hasDeliveries || selectedOutcome != null;

  /// Only a visit without deliveries can be rescheduled.
  bool get triggersReschedule => !hasDeliveries && isRescheduleSelected;

  /// Why the visit cannot close to disable its customer (S6, L7); null
  /// when it can. The customer is disabled only from a visit where nothing
  /// was chosen nor delivered: it then closes without an outcome, keeping
  /// its payments and returns.
  VisitDisableBlocker? get disableBlocker {
    if (hasDeliveries) return VisitDisableBlocker.delivery;
    if (selectedOutcome != null) return VisitDisableBlocker.outcome;
    return null;
  }

  StopStatus get nextStatus =>
      triggersReschedule ? StopStatus.absent : StopStatus.done;

  /// A visit with only a rental delivery carries no outcome, so it is
  /// recorded as a delivery (sale) visit.
  VisitType get visitType =>
      isSaleSelected || hasRentalDeliveries ? VisitType.sale : VisitType.visit;

  VisitSessionState copyWith({
    bool? isSaleSelected,
    Object? selectedOutcome = _unset,
    Object? rescheduleTime = _unset,
    Object? rescheduleError = _unset,
    Object? rescheduleDay = _unset,
    Object? rescheduleDayError = _unset,
    bool? isClosing,
    bool? hasSales,
    bool? hasReturns,
    bool? hasPayments,
    bool? hasRentalDeliveries,
  }) => VisitSessionState(
    isSaleSelected: isSaleSelected ?? this.isSaleSelected,
    selectedOutcome: identical(selectedOutcome, _unset)
        ? this.selectedOutcome
        : selectedOutcome as VisitOutcome?,
    rescheduleTime: identical(rescheduleTime, _unset)
        ? this.rescheduleTime
        : rescheduleTime as TimeOfDay?,
    rescheduleError: identical(rescheduleError, _unset)
        ? this.rescheduleError
        : rescheduleError as RescheduleTimeError?,
    rescheduleDay: identical(rescheduleDay, _unset)
        ? this.rescheduleDay
        : rescheduleDay as DateTime?,
    rescheduleDayError: identical(rescheduleDayError, _unset)
        ? this.rescheduleDayError
        : rescheduleDayError as RescheduleDayError?,
    isClosing: isClosing ?? this.isClosing,
    hasSales: hasSales ?? this.hasSales,
    hasReturns: hasReturns ?? this.hasReturns,
    hasPayments: hasPayments ?? this.hasPayments,
    hasRentalDeliveries: hasRentalDeliveries ?? this.hasRentalDeliveries,
  );
}

/// Why "Dar de baja" cannot close the visit (S6, L7).
enum VisitDisableBlocker {
  /// A sale or a rental delivery was made in the visit.
  delivery,

  /// An outcome without sale was chosen.
  outcome,
}

/// How [VisitSession.close] ended.
sealed class VisitCloseResult {
  const VisitCloseResult();
}

/// The visit with its sales was closed.
final class VisitClosedWithSales extends VisitCloseResult {
  const VisitClosedWithSales();
}

/// The stop was rescheduled for later today, at [at], or without a time
/// when it is null (field-test-6 S4).
final class VisitRescheduled extends VisitCloseResult {
  const VisitRescheduled(this.at);

  final DateTime? at;
}

/// The stop's visit was rescheduled to another day, [to].
final class VisitRescheduledToDay extends VisitCloseResult {
  const VisitRescheduledToDay(this.to);

  final DayReschedule to;
}

/// The visit without sale was closed with its outcome.
final class VisitClosed extends VisitCloseResult {
  const VisitClosed();
}

/// Nothing was saved: the visit cannot close yet, is already closing, or the
/// reschedule time or day is not allowed (see
/// [VisitSessionState.rescheduleError] and
/// [VisitSessionState.rescheduleDayError]).
final class VisitCloseRejected extends VisitCloseResult {
  const VisitCloseRejected();
}

/// Saving failed with [error]; the visit can be closed again.
final class VisitCloseFailed extends VisitCloseResult {
  const VisitCloseFailed(this.error);

  final Object error;
}

/// The decisions of the visit to one stop, keyed by the stop's id: which
/// outcomes are possible, when it can close, how the stop ends and whether
/// the reschedule time is allowed.
class VisitSession extends Notifier<VisitSessionState> {
  VisitSession(this.stopId);

  final String stopId;

  DateTime _now() => ref.read(clockProvider)();

  /// The recorded activity is watched, so a change rebuilds the session
  /// instead of setting its state from a listener, which may run while the
  /// widget tree builds; the rebuild keeps the choices already made.
  @override
  VisitSessionState build() {
    final hasSales = ref.watch(
      stopSalesProvider(stopId).select(
        (sales) => sales.maybeWhen(
          // A cancelled sale no longer makes it a sale visit.
          data: (sales) => sales.any((sale) => !sale.isCancelled),
          orElse: () => false,
        ),
      ),
    );
    final hasReturns = ref.watch(
      visitMovementsProvider(stopId).select(
        (movements) => movements.maybeWhen(
          data: (movements) => movements.any((m) => m.returnedQuantity > 0),
          orElse: () => false,
        ),
      ),
    );
    final hasPayments = ref.watch(
      visitPaymentsProvider(stopId).select(
        (payments) => payments.maybeWhen(
          // A cancelled payment no longer counts.
          data: (payments) => payments.any((payment) => !payment.isCancelled),
          orElse: () => false,
        ),
      ),
    );
    final hasRentalDeliveries = ref.watch(
      visitRentalDeliveriesProvider(stopId).select(
        (deliveries) => deliveries.maybeWhen(
          // A cancelled delivery no longer counts, like a cancelled sale.
          data: (deliveries) => deliveries.any((d) => !d.isCancelled),
          orElse: () => false,
        ),
      ),
    );
    final next = (stateOrNull ?? const VisitSessionState()).copyWith(
      hasSales: hasSales,
      hasReturns: hasReturns,
      hasPayments: hasPayments,
      hasRentalDeliveries: hasRentalDeliveries,
    );
    // Payments clear a selected reschedule, which they no longer allow;
    // returns only clear one for later today (S2).
    final clearsReschedule =
        next.hasPayments ||
        (!next.allowsRescheduleToday && next.rescheduleDay == null);
    if (clearsReschedule && next.isRescheduleSelected) {
      return next.copyWith(selectedOutcome: null);
    }
    return next;
  }

  void selectSaleMode() => state = state.copyWith(isSaleSelected: true);

  void selectVisitMode() => state = state.copyWith(isSaleSelected: false);

  /// Picks [outcome]. A reschedule that cannot go later today starts on
  /// the first other day.
  void selectOutcome(VisitOutcome outcome) {
    if (!state.isOutcomeEnabled(outcome)) return;
    state = state.copyWith(selectedOutcome: outcome);
    if (outcome.triggersReschedule &&
        !state.allowsRescheduleToday &&
        state.rescheduleDay == null) {
      selectRescheduleDay(rescheduleDayOptions.first);
    }
  }

  /// The time the picker opens at: the chosen one, else an hour from now.
  TimeOfDay initialRescheduleTime() =>
      state.rescheduleTime ??
      TimeOfDay.fromDateTime(_now().add(const Duration(hours: 1)));

  /// The days ahead a visit can be rescheduled to, besides today.
  List<DateTime> get rescheduleDayOptions => rescheduleDays(_now());

  /// The current moment, for labelling the day options.
  DateTime currentTime() => _now();

  void setRescheduleTime(TimeOfDay time) {
    state = state.copyWith(
      rescheduleTime: time,
      rescheduleError: _timeErrorFor(state.rescheduleDay, time),
    );
  }

  /// Picks the day of the new stop; null is today. A time for today must be
  /// later today, while any time fits another day; none is needed for
  /// either (field-test-6 S4).
  void selectRescheduleDay(DateTime? day) {
    if (day == null && !state.allowsRescheduleToday) return;
    final date = day == null ? null : DateTime(day.year, day.month, day.day);
    state = state.copyWith(
      rescheduleDay: date,
      rescheduleDayError: date == null
          ? null
          : checkRescheduleDay(now: _now(), day: date),
      rescheduleError: _timeErrorFor(date, state.rescheduleTime),
    );
  }

  /// Only a chosen time for today can be wrong; a missing one is fine.
  RescheduleTimeError? _timeErrorFor(DateTime? day, TimeOfDay? time) {
    if (day != null || time == null) return null;
    final now = _now();
    return checkRescheduleTime(now: now, at: _today(now, time));
  }

  /// Records the visit and closes, or reschedules, its stop.
  ///
  /// [toDisable] closes a visit where nothing was chosen nor delivered,
  /// without an outcome, before its customer is disabled (S6, L7).
  Future<VisitCloseResult> close({
    String observations = '',
    bool toDisable = false,
  }) async {
    final current = state;
    final stop = ref.read(routeStopByIdProvider(stopId));
    final allowed = toDisable
        ? current.disableBlocker == null
        : current.canClose;
    if (current.isClosing || !allowed || stop == null) {
      return const VisitCloseRejected();
    }

    DateTime? rescheduleAt;
    DayReschedule? rescheduleToDay;
    var rescheduleToday = false;
    if (current.triggersReschedule) {
      final now = _now();
      final time = current.rescheduleTime;
      final day = current.rescheduleDay;
      if (day != null) {
        final error = checkRescheduleDay(now: now, day: day);
        if (error != null) {
          state = state.copyWith(rescheduleDayError: error);
          return const VisitCloseRejected();
        }
        rescheduleToDay = DayReschedule(
          day,
          hour: time?.hour,
          minute: time?.minute,
        );
      } else {
        if (!current.allowsRescheduleToday) return const VisitCloseRejected();
        rescheduleToday = true;
        // Without a time the new stop has none (field-test-6 S4).
        rescheduleAt = time == null ? null : _today(now, time);
        final error = rescheduleAt == null
            ? null
            : checkRescheduleTime(now: now, at: rescheduleAt);
        if (error != null) {
          state = state.copyWith(rescheduleError: error);
          return const VisitCloseRejected();
        }
      }
    }

    state = state.copyWith(isClosing: true);
    try {
      await ref
          .read(completeVisitUseCaseProvider)
          .execute(
            stopId: stop.id,
            customerId: stop.customer.id,
            visitType: toDisable ? VisitType.visit : current.visitType,
            nextStatus: current.nextStatus,
            outcomeId: current.hasDeliveries
                ? null
                : current.selectedOutcome?.id,
            observations: observations.isNotEmpty ? observations : null,
            rescheduleAt: rescheduleAt,
            rescheduleToDay: rescheduleToDay,
            rescheduleToday: rescheduleToday,
          );
    } catch (error) {
      if (!ref.mounted) return VisitCloseFailed(error);
      // The time or day can stop being valid while the close is saved.
      final isValidation = error is ValidationFailure;
      final rescheduleError = isValidation && rescheduleAt != null
          ? checkRescheduleTime(now: _now(), at: rescheduleAt)
          : null;
      final rescheduleDayError = isValidation && rescheduleToDay != null
          ? checkRescheduleDay(now: _now(), day: rescheduleToDay.day)
          : null;
      if (rescheduleError != null || rescheduleDayError != null) {
        state = state.copyWith(
          isClosing: false,
          rescheduleError: rescheduleError,
          rescheduleDayError: rescheduleDayError,
        );
        return const VisitCloseRejected();
      }
      state = state.copyWith(isClosing: false);
      return VisitCloseFailed(error);
    }

    if (current.hasSales) return const VisitClosedWithSales();
    if (rescheduleToday) return VisitRescheduled(rescheduleAt);
    if (rescheduleToDay != null) return VisitRescheduledToDay(rescheduleToDay);
    return const VisitClosed();
  }

  static DateTime _today(DateTime now, TimeOfDay time) =>
      DateTime(now.year, now.month, now.day, time.hour, time.minute);
}

final visitSessionProvider = NotifierProvider.autoDispose
    .family<VisitSession, VisitSessionState, String>(VisitSession.new);
