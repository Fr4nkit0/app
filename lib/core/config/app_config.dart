/// Server base URL, injected at build time:
/// `flutter run --dart-define=API_BASE_URL=https://host/api/v1`.
const String apiBaseUrl = String.fromEnvironment('API_BASE_URL');

/// Monthly rental subscription and units in favor (ADR 0007 of the server):
/// off unless the build sets
/// `--dart-define=RENTAL_SUBSCRIPTION=true`, since a server without that
/// deploy rejects sales with prepaid units. Read it through
/// `rentalSubscriptionEnabledProvider` so tests can turn it on.
const bool rentalSubscriptionEnabled = bool.fromEnvironment(
  'RENTAL_SUBSCRIPTION',
);

/// Deliveries fully paid with units in favor recorded as rental deliveries
/// instead of $0 sales (S1): off unless the build sets
/// `--dart-define=RENTAL_DELIVERIES=true`, since a server without that
/// deploy does not know them. Read it through
/// `rentalDeliveriesEnabledProvider` so tests can turn it on.
const bool rentalDeliveriesEnabled = bool.fromEnvironment('RENTAL_DELIVERIES');
