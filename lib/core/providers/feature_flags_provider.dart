import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';

/// Whether rental deliveries are on, from what the build knows (S10): the
/// [define] (`--dart-define=RENTAL_DELIVERIES=true`) always turns them on;
/// without it, only a debug or profile build ([release] false) that is not
/// running under `flutter test` ([underTest] false) has them, so a
/// developer tries them without recompiling and the tests stay
/// deterministic.
bool rentalDeliveriesOn({
  required bool define,
  required bool release,
  required bool underTest,
}) => define || (!release && !underTest);

/// Whether a sale whose every unit comes from the units in favor is
/// recorded as a rental delivery, with no sale and no payment (S1). Off,
/// it stays a $0 sale as before.
///
/// On in debug and profile builds outside `flutter test`; a release build
/// needs `--dart-define=RENTAL_DELIVERIES=true` (see [rentalDeliveriesOn]).
/// Every production path (the sync service, the engine, the background
/// job, the use cases) reads this provider, never the constant. Tests
/// override it.
final rentalDeliveriesEnabledProvider = Provider<bool>(
  (ref) => rentalDeliveriesOn(
    define: rentalDeliveriesEnabled,
    release: kReleaseMode,
    underTest: _runningUnderFlutterTest(),
  ),
);

/// `flutter test` sets FLUTTER_TEST in the test process. The web has no
/// process environment (and never runs `flutter test` this way).
bool _runningUnderFlutterTest() =>
    !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

/// `--dart-define=TRANSFER_DATE=true` turns on [transferDateEnabledProvider].
const bool transferDateEnabled = bool.fromEnvironment('TRANSFER_DATE');

/// Whether the driver records the day of a transfer and the push sends it
/// as `payments.transfer_date` (S1, #15). Off by default in every build
/// until the server that accepts the field is in production; only
/// `--dart-define=TRANSFER_DATE=true` turns it on. Tests override it.
final transferDateEnabledProvider = Provider<bool>(
  (ref) => transferDateEnabled,
);

/// `--dart-define=DRIVER_EXPENSES=true` turns on
/// [driverExpensesEnabledProvider].
const bool driverExpensesEnabled = bool.fromEnvironment('DRIVER_EXPENSES');

/// Whether the driver records the day's expenses (S2, #16): the "Gastos"
/// screen, the cash to hand in on the day summary, the push of
/// `driver_expenses` and `driver_expense_cancellations` and their download.
/// Off by default in every build until the server that accepts them is in
/// production; only `--dart-define=DRIVER_EXPENSES=true` turns it on. Off,
/// nothing is queued, pushed or stored. Tests override it.
final driverExpensesEnabledProvider = Provider<bool>(
  (ref) => driverExpensesEnabled,
);

/// `--dart-define=MERCADOPAGO_LINKS=true` turns on
/// [mercadoPagoLinksEnabledProvider].
const bool mercadoPagoLinksEnabled = bool.fromEnvironment('MERCADOPAGO_LINKS');

/// Whether a transfer can be charged with a Mercado Pago QR (a payment
/// link the server creates) instead of being recorded by hand. Off by
/// default in every build until the server that creates the links is in
/// production; only `--dart-define=MERCADOPAGO_LINKS=true` turns it on.
/// Off, nothing changes in the app. Tests override it.
final mercadoPagoLinksEnabledProvider = Provider<bool>(
  (ref) => mercadoPagoLinksEnabled,
);

/// `--dart-define=RENTAL_PREPAYMENTS=true` turns on
/// [rentalPrepaymentsEnabledProvider].
const bool rentalPrepaymentsEnabled = bool.fromEnvironment(
  'RENTAL_PREPAYMENTS',
);

/// Whether the driver records rental prepayments (S6, #7): "Adelantar
/// cuotas" and "Pagado hasta" on the rental, the "Alquileres adelantados"
/// line of the day's cash, the push of `rental_prepayments` and
/// `rental_prepayment_cancellations` and their download. Off by default in
/// every build until the server that accepts them is in production; only
/// `--dart-define=RENTAL_PREPAYMENTS=true` turns it on. Off, nothing is
/// queued, pushed or stored. Tests override it.
final rentalPrepaymentsEnabledProvider = Provider<bool>(
  (ref) => rentalPrepaymentsEnabled,
);
