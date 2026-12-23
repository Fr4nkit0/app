import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/route/data/repositories/new_customer_stop.repository.dart';

/// What "Visitar ahora" did for a customer (S3).
sealed class VisitNowResult {
  const VisitNowResult();
}

/// The customer already had a stop on today's route: nothing was written.
final class VisitNowExistingStop extends VisitNowResult {
  const VisitNowExistingStop(this.stopId);

  final String stopId;
}

/// The customer joined today's route with a new pending stop.
final class VisitNowAddedStop extends VisitNowResult {
  const VisitNowAddedStop(this.stopId);

  final String stopId;
}

/// There is no route of today on the server to add the customer to:
/// nothing was written.
final class VisitNowNoRouteToday extends VisitNowResult {
  const VisitNowNoRouteToday();
}

/// The driver visits a customer now from its profile (S3, ADR 0005): the
/// customer's stop of today when it has one, else a new pending stop on
/// today's route, placed right after the stop being attended. The check and
/// the add run in one unit of work, so a customer never gets a second stop
/// today (the server would reject it as stop_exists).
class VisitNowUseCase {
  const VisitNowUseCase({
    required NewCustomerStopRepository stops,
    required TransactionRunner transaction,
    DateTime Function() now = DateTime.now,
  }) : _stops = stops,
       _transaction = transaction,
       _now = now;

  final NewCustomerStopRepository _stops;
  final TransactionRunner _transaction;
  final DateTime Function() _now;

  Future<VisitNowResult> execute(String customerId) => _transaction(() async {
    final existing = await _stops.todayStopIdOf(customerId);
    if (existing != null) return VisitNowExistingStop(existing);
    final now = _now();
    // The stop starts at the minute of the tap.
    final at = DateTime(now.year, now.month, now.day, now.hour, now.minute);
    final added = await _stops.addNewCustomerStop(customerId, at);
    return added == null
        ? const VisitNowNoRouteToday()
        : VisitNowAddedStop(added);
  });
}
