import 'package:app/features/visits/domain/models/visit.dart';
import 'package:app/features/visits/domain/models/visit_outcome.dart';

abstract class VisitRepository {
  Future<void> recordVisit(Visit visit);
  Stream<List<Visit>> watchVisitsForStop(String routeStopId);
  Stream<List<VisitOutcome>> watchOutcomes();

  /// The visit with [visitId], or null when it does not exist.
  Future<Visit?> findVisit(String visitId);

  /// The outcome with [id], enabled or not, or null when it does not exist.
  Future<VisitOutcome?> findOutcome(int id);

  /// Whether a sale that is not cancelled was recorded at the stop; sales
  /// carry the stop's id.
  Future<bool> stopHasSales(String routeStopId);

  /// The customer's visit of [today], as records made in a visit carry it
  /// (its stop's id): the stop of [customerId] whose visit is in progress
  /// (pending on [today]'s route, not closed, with something already
  /// recorded in it), else the stop visited on [today]'s route, the latest
  /// when there are several; null when the device has neither. A stop not
  /// started yet links nothing, so it answers null too.
  Future<String?> todayVisitIdFor(String customerId, {required DateTime today});

  /// Replaces the outcome and notes of the visit (null [observations] clears
  /// them), stamps [modifiedAt] and queues the edit for push.
  Future<void> editVisit(
    String visitId, {
    required int outcomeId,
    String? observations,
    required DateTime modifiedAt,
  });

  /// The latest visit recorded at [routeStopId] (by arrival), the one that
  /// decides how the stop ended; null when none is recorded.
  Future<Visit?> latestVisitForStop(String routeStopId);

  /// Turns the visit into a delivered one (S3, #11): no outcome, a delivery
  /// visit type and [observations] as its notes, stamps [modifiedAt] and
  /// queues the edit for push.
  Future<void> markVisitDelivered(
    String visitId, {
    String? observations,
    required DateTime modifiedAt,
  });
}
