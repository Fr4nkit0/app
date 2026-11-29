import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';

/// Whether the rental subscription, its units in favor and the prepaid
/// units of a sale are on (S14). Off, the app behaves as before them: none
/// of their entities is downloaded, shown or sent. Tests override it.
final rentalSubscriptionEnabledProvider = Provider<bool>(
  (ref) => rentalSubscriptionEnabled,
);

/// Whether a sale whose every unit comes from the units in favor is
/// recorded as a rental delivery, with no sale and no payment (S1). Off,
/// it stays a $0 sale as before. Tests override it.
final rentalDeliveriesEnabledProvider = Provider<bool>(
  (ref) => rentalDeliveriesEnabled,
);
