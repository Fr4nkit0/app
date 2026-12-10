import 'package:uuid/uuid.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/route/data/repositories/route.repository.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/visits/data/repositories/visit.repository.dart';
import 'package:app/features/visits/domain/models/visit.dart';
import 'package:app/features/visits/domain/models/visit_type.dart';
import 'package:app/features/visits/domain/reschedule_time.dart';

class CompleteVisitUseCase {
  const CompleteVisitUseCase({
    required RouteRepository routeRepo,
    required VisitRepository visitRepo,
    required TransactionRunner transaction,
    DateTime Function() now = DateTime.now,
  }) : _routeRepo = routeRepo,
       _visitRepo = visitRepo,
       _transaction = transaction,
       _now = now;

  final RouteRepository _routeRepo;
  final VisitRepository _visitRepo;
  final TransactionRunner _transaction;
  final DateTime Function() _now;

  /// Records the visit and closes its stop with [nextStatus], or, with
  /// [rescheduleToday] (or a [rescheduleAt]), marks the stop rescheduled and
  /// adds a new stop to today's route: at [rescheduleAt], which must be
  /// later the same day, or without a time when it is null (field-test-6
  /// S4); or, with [rescheduleToDay], marks the stop rescheduled and keeps
  /// the visit for that day, which must be one of [rescheduleDays] (else a
  /// [ValidationFailure]), in one unit of work. A reschedule for today and
  /// [rescheduleToDay] exclude each other.
  Future<void> execute({
    required String stopId,
    required String customerId,
    required VisitType visitType,
    required StopStatus nextStatus,
    int? outcomeId,
    String? observations,
    DateTime? rescheduleAt,
    DayReschedule? rescheduleToDay,
    bool rescheduleToday = false,
  }) async {
    final isToday = rescheduleToday || rescheduleAt != null;
    if (isToday && rescheduleToDay != null) {
      throw ArgumentError('A reschedule goes to today or to another day.');
    }
    final now = _now();
    if (rescheduleAt != null) {
      final error = checkRescheduleTime(now: now, at: rescheduleAt);
      if (error != null) {
        throw ValidationFailure(rescheduleTimeMessage(error));
      }
    }
    if (rescheduleToDay != null) {
      final error = checkRescheduleDay(now: now, day: rescheduleToDay.day);
      if (error != null) {
        throw ValidationFailure(rescheduleDayMessage(error));
      }
    }

    await _transaction(() async {
      // Step 1: record visit FIRST (spec F2 order).
      await _visitRepo.recordVisit(
        Visit(
          visitId: const Uuid().v4(),
          routeStopId: stopId,
          customerId: customerId,
          visitType: visitType,
          // Outcomes explain a visit without sale; a sale carries none.
          outcomeId: outcomeId,
          arrivedAt: now,
          observations: observations,
        ),
      );

      // Step 2: close the stop ONLY if recordVisit succeeded.
      if (isToday) {
        await _routeRepo.rescheduleStop(stopId, rescheduleAt);
      } else if (rescheduleToDay != null) {
        await _routeRepo.rescheduleStopToDay(stopId, rescheduleToDay);
      } else {
        await _routeRepo.markStop(stopId, nextStatus);
      }
    });
  }
}
