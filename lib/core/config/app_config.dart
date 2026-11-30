/// Server base URL, injected at build time:
/// `flutter run --dart-define=API_BASE_URL=https://host/api/v1`.
const String apiBaseUrl = String.fromEnvironment('API_BASE_URL');

/// Deliveries fully paid with units in favor recorded as rental deliveries
/// instead of $0 sales (S1), forced on by
/// `--dart-define=RENTAL_DELIVERIES=true`. A release build needs it, once
/// the server has that deploy (a server without it does not know them);
/// debug and profile builds have them on without it (S10). Never read this
/// constant directly: read `rentalDeliveriesEnabledProvider`, which decides
/// with the build mode and lets tests turn it on or off.
const bool rentalDeliveriesEnabled = bool.fromEnvironment('RENTAL_DELIVERIES');
