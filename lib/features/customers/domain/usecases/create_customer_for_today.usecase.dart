import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/domain/models/opening_balance.dart';
import 'package:app/features/customers/domain/usecases/create.customer.usecase.dart';
import 'package:app/features/route/data/repositories/new_customer_stop.repository.dart';

/// A customer signed up from the route and visited today, with its stop on
/// today's route; [stopId] is null when there was no route of today to add
/// it to.
class CustomerForToday {
  const CustomerForToday({required this.customer, required this.stopId});

  final Customer customer;
  final String? stopId;
}

/// The driver signs a customer up on the street and visits it today
/// (field-test-4 S7, L10, L11; ADR 0005): the customer, the preferences
/// the driver typed (none is fine) and its stop on today's route are stored
/// and queued in one unit of work, so one push carries them.
class CreateCustomerForTodayUseCase {
  CreateCustomerForTodayUseCase({
    required CreateCustomerUseCase createCustomer,
    required NewCustomerStopRepository stops,
    DateTime Function() now = DateTime.now,
  }) : _createCustomer = createCustomer,
       _stops = stops,
       _now = now;

  final CreateCustomerUseCase _createCustomer;
  final NewCustomerStopRepository _stops;
  final DateTime Function() _now;

  /// Stores [customer] like [CreateCustomerUseCase.execute], with only the
  /// preferences the driver typed: none is created for them. With a route
  /// of today on the server, the same unit of work adds the customer's stop
  /// at the sign-up time, placed right after the stop being attended;
  /// without one, only the customer is stored.
  Future<CustomerForToday> execute(
    Customer customer, {
    OpeningBalance opening = OpeningBalance.none,
  }) async {
    final now = _now();
    // The stop starts at the sign-up minute.
    final at = DateTime(now.year, now.month, now.day, now.hour, now.minute);
    String? stopId;
    final stored = await _createCustomer.execute(
      customer,
      opening: opening,
      // Visited today, it joins the route without a weekly preference.
      preferenceRequired: false,
      alongside: (stored) async {
        stopId = await _stops.addNewCustomerStop(stored.id, at);
      },
    );
    return CustomerForToday(customer: stored, stopId: stopId);
  }
}
