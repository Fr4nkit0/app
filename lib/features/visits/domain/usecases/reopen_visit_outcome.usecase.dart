import 'package:app/features/visits/data/repositories/visit.repository.dart';
import 'package:app/features/visits/domain/models/visit_outcome.dart';
import 'package:app/features/visits/domain/models/visit_summary.dart';

/// A stop closed today without a sale (Ausente, Sin pedido) turns into an
/// operation when the customer shows up later the same day (S3, #11): the
/// same visit becomes delivered.
///
/// The sale, debt payment and container return use cases call it inside
/// their unit of work, BEFORE recording anything, so the visit edit is
/// queued before the records and the push sends the visit (with
/// `modified_at`) ahead of them. It opens no unit of work of its own.
class ReopenVisitOutcome {
  const ReopenVisitOutcome({
    required VisitRepository visitRepo,
    DateTime Function() now = DateTime.now,
  }) : _visitRepo = visitRepo,
       _now = now;

  final VisitRepository _visitRepo;
  final DateTime Function() _now;

  /// Turns the latest visit of [stopId] into a delivered visit when it was
  /// closed today with an outcome that does not reschedule: no outcome, a
  /// delivery visit type, its notes with [traceFor] appended and stamped
  /// now, with its edit queued for push. Returns whether it did.
  ///
  /// A null [stopId], a stop whose visit is still open (none recorded), a
  /// visit of another day, a rescheduled one (Reprogramar) or one already
  /// delivered stay as they are.
  Future<bool> call(String? stopId) async {
    if (stopId == null) return false;
    final visit = await _visitRepo.latestVisitForStop(stopId);
    final outcomeId = visit?.outcomeId;
    if (visit == null || outcomeId == null) return false;
    final now = _now();
    if (!_sameDay(visit.arrivedAt, now)) return false;
    final outcome = await _visitRepo.findOutcome(outcomeId);
    if (outcome == null || outcome.triggersReschedule) return false;

    await _visitRepo.markVisitDelivered(
      visit.visitId,
      observations: withTrace(visit.observations, outcome),
      modifiedAt: now,
    );
    return true;
  }

  /// The note kept on the visit of how it was closed before: "Antes:
  /// Ausente". The server keeps its own outcome history.
  static String traceFor(VisitOutcome previous) => 'Antes: ${previous.name}';

  /// [notes] followed by the [traceFor] of [previous].
  static String withTrace(String? notes, VisitOutcome previous) {
    final trace = traceFor(previous);
    final current = notes?.trim() ?? '';
    return current.isEmpty ? trace : '$current · $trace';
  }

  /// Whether the visit of a closed stop can still turn into an operation:
  /// the same rule as the edit of a visit without sale (today, not
  /// delivered, an outcome that does not reschedule). The stop must not be
  /// rescheduled either; the caller checks its status.
  static bool canReopen(VisitSummary? visit, DateTime now) =>
      visit?.isEditableOn(now) ?? false;

  static bool _sameDay(DateTime a, DateTime b) {
    final x = a.toLocal();
    final y = b.toLocal();
    return x.year == y.year && x.month == y.month && x.day == y.day;
  }
}
