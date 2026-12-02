/// Today's stop of a customer the driver signs up on the street
/// (field-test-4 S7, ADR 0005).
abstract interface class NewCustomerStopRepository {
  /// Whether today's route can take a new customer's stop: the driver has
  /// a route for today and the server already has it.
  Future<bool> hasTodayRoute();

  /// Adds a pending stop of [customerId] at [at] to today's route, right
  /// after the stop being attended (a pending stop whose open visit has
  /// something recorded), else after the stop closed most recently, or
  /// first among the pending stops when none was closed yet; the pending stops
  /// after it move one place down, closed stops keep theirs. Queues the
  /// stop and the route's new order.
  ///
  /// Returns the stop's id, or null when there is no route of today on the
  /// server ([hasTodayRoute] false): nothing is written then. Writes
  /// several rows: callers run it in a unit of work.
  Future<String?> addNewCustomerStop(String customerId, DateTime at);
}
