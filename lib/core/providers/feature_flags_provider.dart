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
