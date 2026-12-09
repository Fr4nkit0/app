import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:app/core/presentation/failure_message.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/domain/models/customer.address.dart';
import 'package:app/features/customers/domain/models/customer.preference.dart';
import 'package:app/features/customers/presentation/providers/customer_usecase_providers.dart';
import 'package:uuid/uuid.dart';

import 'customer_form_state.dart';

class CustomerForm extends Notifier<CustomerFormState> {
  bool? _joinedTodayRoute;

  /// The preference the form starts with; dropped while untouched when the
  /// customer is visited today (S6), where a preference is optional.
  late CustomerPreference _seededPreference;

  /// After a save for today ([submitForToday]), whether the customer got a
  /// stop on today's route, as the use case answered (T8 A3); null before
  /// that save or after a plain [submit]. Set before
  /// [CustomerFormState.isSuccess], so a success listener reads it.
  bool? get joinedTodayRoute => _joinedTodayRoute;

  @override
  CustomerFormState build() {
    _joinedTodayRoute = null;
    _seededPreference = CustomerPreference(
      id: const Uuid().v4(),
      dayOfWeek: 1, // Lunes
      timeWindowStart: '09:00',
      timeWindowEnd: '18:00',
    );
    return CustomerFormState(preferences: [_seededPreference]);
  }

  /// From the route, whether the customer is visited [today] (S6). Today the
  /// preferences are optional, so the untouched default one is dropped;
  /// another day needs one, so the default comes back when none is left.
  /// Whatever the driver typed is kept either way.
  void chooseVisitToday(bool today) {
    final preferences = state.preferences;
    if (today) {
      if (preferences.length == 1 &&
          identical(preferences.single, _seededPreference)) {
        state = state.copyWith(preferences: const [], errorMessage: null);
      }
    } else if (preferences.isEmpty) {
      state = state.copyWith(
        preferences: [_seededPreference],
        errorMessage: null,
      );
    }
  }

  void nextStep() {
    if (state.isCurrentStepValid && state.currentStep < 2) {
      state = state.copyWith(
        currentStep: state.currentStep + 1,
        errorMessage: null,
      );
    } else if (!state.isCurrentStepValid) {
      state = state.copyWith(
        errorMessage: 'Please fill in the required fields.',
      );
    }
  }

  void previousStep() {
    if (state.currentStep > 0) {
      state = state.copyWith(
        currentStep: state.currentStep - 1,
        errorMessage: null,
      );
    }
  }

  void updateName(String name) {
    state = state.copyWith(name: name, errorMessage: null);
  }

  void updatePhone(String phone) {
    state = state.copyWith(phone: phone, errorMessage: null);
  }

  void updateStreet(String street) {
    state = state.copyWith(street: street, errorMessage: null);
  }

  void updateNeighborhood(String neighborhood) {
    state = state.copyWith(neighborhood: neighborhood, errorMessage: null);
  }

  void updateApartment(String apartment) {
    state = state.copyWith(apartment: apartment);
  }

  void updateFloor(String floor) {
    state = state.copyWith(floor: floor);
  }

  void updateVisualReference(String visualReference) {
    state = state.copyWith(visualReference: visualReference);
  }

  void updateCoordinates(double? latitude, double? longitude) {
    state = state.copyWith(latitude: latitude, longitude: longitude);
  }

  void addPreference() {
    state = state.copyWith(
      preferences: [
        ...state.preferences,
        CustomerPreference(
          id: const Uuid().v4(),
          dayOfWeek: 1,
          timeWindowStart: '08:00',
          timeWindowEnd: '12:00',
        ),
      ],
      errorMessage: null,
    );
  }

  /// Removes the preference [id]; the last one stays unless [allowEmpty]
  /// (a customer visited today needs none).
  void removePreference(String id, {bool allowEmpty = false}) {
    if (!allowEmpty && state.preferences.length <= 1) {
      state = state.copyWith(
        errorMessage: 'At least one preference is required.',
      );
      return;
    }
    state = state.copyWith(
      preferences: state.preferences.where((p) => p.id != id).toList(),
      errorMessage: null,
    );
  }

  void updatePreference(
    String id, {
    int? dayOfWeek,
    String? timeWindowStart,
    String? timeWindowEnd,
  }) {
    state = state.copyWith(
      preferences: [
        for (final p in state.preferences)
          if (p.id == id)
            p.copyWith(
              dayOfWeek: dayOfWeek ?? p.dayOfWeek,
              timeWindowStart: timeWindowStart ?? p.timeWindowStart,
              timeWindowEnd: timeWindowEnd ?? p.timeWindowEnd,
            )
          else
            p,
      ],
      errorMessage: null,
    );
  }

  /// Opens the optional opening balance section.
  void showOpeningBalance() {
    state = state.copyWith(isOpeningBalanceShown: true);
  }

  /// Folds the opening balance section and drops what was typed in it.
  void clearOpeningBalance() {
    state = state.copyWith(
      isOpeningBalanceShown: false,
      openingDebt: '',
      openingContainers: const {},
      errorMessage: null,
    );
  }

  void updateOpeningDebt(String debt) {
    state = state.copyWith(openingDebt: debt, errorMessage: null);
  }

  /// The containers of [containerType] the customer already holds.
  void updateOpeningContainers(String containerType, String count) {
    state = state.copyWith(
      openingContainers: {...state.openingContainers, containerType: count},
      errorMessage: null,
    );
  }

  /// Saves the customer with the typed preferences.
  Future<void> submit() => _save(visitToday: false);

  /// Saves a customer signed up from the route and visited today (S7): it
  /// keeps only the typed preferences, possibly none (S6), and joins today's
  /// route when there is one.
  Future<void> submitForToday() => _save(visitToday: true);

  Future<void> _save({required bool visitToday}) async {
    if (state.currentStep != 2) return;
    if (!state.isOpeningBalanceValid) {
      state = state.copyWith(
        errorMessage:
            state.openingDebtError ?? state.openingContainerErrors.values.first,
      );
      return;
    }
    if (!state.isStepValid(preferenceOptional: visitToday)) return;

    state = state.copyWith(isSubmitting: true, errorMessage: null);

    try {
      final customerId = const Uuid().v4();
      final addressId = const Uuid().v4();

      final customer = Customer(
        id: customerId,
        name: state.name,
        phone: state.phone.isEmpty ? null : state.phone,
        addresses: [
          CustomerAddress(
            id: addressId,
            street: state.street,
            neighborhood: state.neighborhood.isEmpty
                ? null
                : state.neighborhood,
            apartment: state.apartment.isEmpty ? null : state.apartment,
            floor: state.floor.isEmpty ? null : state.floor,
            visualReference: state.visualReference.isEmpty
                ? null
                : state.visualReference,
            latitude: state.latitude,
            longitude: state.longitude,
          ),
        ],
        preferences: state.preferences
            .map<CustomerPreference>((p) => p.copyWith())
            .toList(),
      );

      final Customer stored;
      if (visitToday) {
        final result = await ref
            .read(createCustomerForTodayUseCaseProvider)
            .execute(customer, opening: state.openingBalance);
        _joinedTodayRoute = result.stopId != null;
        stored = result.customer;
      } else {
        stored = await ref
            .read(createCustomerUseCaseProvider)
            .execute(customer, opening: state.openingBalance);
      }

      state = state.copyWith(
        isSubmitting: false,
        isSuccess: true,
        createdCustomer: stored,
      );
    } catch (e) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: failureMessage(
          e,
          fallback: 'No se guardó el cliente. Reintentá.',
        ),
      );
    }
  }
}

final customerFormProvider =
    NotifierProvider.autoDispose<CustomerForm, CustomerFormState>(
      () => CustomerForm(),
    );
