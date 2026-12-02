import 'package:uuid/uuid.dart';

import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/domain/models/customer.preference.dart';
import 'package:app/features/customers/domain/models/opening_balance.dart';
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
/// (field-test-4 S7, L10, L11; ADR 0005): the customer, its preference for
/// today and its stop on today's route are stored and queued in one unit of
/// work, so one push carries them.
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

  /// How long the preference for today lasts from the sign-up time.
  static const visitWindow = Duration(hours: 3);

  /// Stores [customer] like [CreateCustomerUseCase.execute], with one
  /// preference instead of the typed ones: today's weekday from the sign-up
  /// time (`HH:mm`) to [visitWindow] later (open-ended when that passes
  /// midnight). With a route of today on the server, the same unit of work
  /// adds the customer's stop at the sign-up time, placed right after the
  /// stop being attended; without one, only the customer and its
  /// preference are stored.
  Future<CustomerForToday> execute(
    Customer customer, {
    OpeningBalance opening = OpeningBalance.none,
  }) async {
    final now = _now();
    // The stop and the preference start at the sign-up minute.
    final at = DateTime(now.year, now.month, now.day, now.hour, now.minute);
    String? stopId;
    final stored = await _createCustomer.execute(
      Customer(
        id: customer.id,
        name: customer.name,
        phone: customer.phone,
        addresses: customer.addresses,
        preferences: [_todayPreference(at)],
      ),
      opening: opening,
      alongside: (stored) async {
        stopId = await _stops.addNewCustomerStop(stored.id, at);
      },
    );
    return CustomerForToday(customer: stored, stopId: stopId);
  }

  /// Today's weekday (0 is Sunday) from [at] to [visitWindow] later.
  CustomerPreference _todayPreference(DateTime at) {
    final end = at.add(visitWindow);
    return CustomerPreference(
      id: _newId(),
      dayOfWeek: at.weekday % 7,
      timeWindowStart: _hhmm(at),
      timeWindowEnd: end.day == at.day ? _hhmm(end) : null,
    );
  }

  static String _hhmm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}';
}
