import 'package:uuid/uuid.dart';

import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/domain/models/customer.preference.dart';
import 'package:app/features/customers/domain/models/opening_balance.dart';
import 'package:app/features/customers/domain/models/preference_details.dart';
import 'package:app/features/customers/domain/usecases/create.customer.usecase.dart';
import 'package:app/features/route/data/repositories/new_customer_stop.repository.dart';

String _uuidV4() => const Uuid().v4();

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
/// the driver typed (or, with none, one for today's weekday) and its stop on
/// today's route are stored and queued in one unit of work, so one push
/// carries them.
class CreateCustomerForTodayUseCase {
  CreateCustomerForTodayUseCase({
    required CreateCustomerUseCase createCustomer,
    required NewCustomerStopRepository stops,
    DateTime Function() now = DateTime.now,
    String Function() newId = _uuidV4,
  }) : _createCustomer = createCustomer,
       _stops = stops,
       _now = now,
       _newId = newId;

  final CreateCustomerUseCase _createCustomer;
  final NewCustomerStopRepository _stops;
  final DateTime Function() _now;
  final String Function() _newId;

  /// Stores [customer] like [CreateCustomerUseCase.execute] with the
  /// preferences the driver typed, kept exactly as typed. Without any, it
  /// also stores an enabled preference for today's weekday with no window
  /// (field-test-8 S2): the server lists a customer in a weekday folder by
  /// its preferences, so the customer shows up in today's folder once
  /// synced. Days follow the server (0 is Sunday), Sunday included, as
  /// [PreferenceDetails] allows it. With a route of today on the server,
  /// the same unit of work adds the customer's stop at the sign-up time,
  /// placed right after the stop being attended; without one, only the
  /// customer and its preferences are stored.
  Future<CustomerForToday> execute(
    Customer customer, {
    OpeningBalance opening = OpeningBalance.none,
  }) async {
    final now = _now();
    // The stop starts at the sign-up minute.
    final at = DateTime(now.year, now.month, now.day, now.hour, now.minute);
    String? stopId;
    final stored = await _createCustomer.execute(
      customer.preferences.isEmpty
          ? _withTodayPreference(customer, now)
          : customer,
      opening: opening,
      // Visited today, it joins the route whatever its weekly preferences;
      // without typed ones it still carries today's.
      preferenceRequired: false,
      alongside: (stored) async {
        stopId = await _stops.addNewCustomerStop(stored.id, at);
      },
    );
    return CustomerForToday(customer: stored, stopId: stopId);
  }

  /// [customer] with an all-day preference for [now]'s weekday.
  Customer _withTodayPreference(Customer customer, DateTime now) => Customer(
    id: customer.id,
    name: customer.name,
    number: customer.number,
    phone: customer.phone,
    addresses: customer.addresses,
    debtAmount: customer.debtAmount,
    productLabels: customer.productLabels,
    preferences: [
      CustomerPreference(
        id: _newId(),
        // DateTime counts Sunday as 7, the server as 0.
        dayOfWeek: now.weekday % 7,
        timeWindowStart: PreferenceDetails.noStart,
      ),
    ],
  );
}
