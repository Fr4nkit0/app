import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';

/// Whether the rental subscription, its units in favor and the prepaid
/// units of a sale are on (S14). Off, the app behaves as before them: none
/// of their entities is downloaded, shown or sent. Tests override it.
final rentalSubscriptionEnabledProvider = Provider<bool>(
  (ref) => rentalSubscriptionEnabled,
);
