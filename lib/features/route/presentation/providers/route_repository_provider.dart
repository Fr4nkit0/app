import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/presentation/providers/customer_count_provider.dart';
import 'package:app/features/route/data/repositories/drift_route_repository.dart';
import 'package:app/features/route/data/repositories/new_customer_stop.repository.dart';
import 'package:app/features/route/data/repositories/route.repository.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/route_stop_filter.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/domain/usecases/reorder_day_stops.usecase.dart';
import 'package:app/features/route/domain/usecases/visit_now.usecase.dart';

final routeRepositoryProvider = Provider<RouteRepository>(
  (ref) => DriftRouteRepository(
    ref.watch(databaseProvider),
    now: ref.watch(clockProvider),
  ),
);

/// Adds the stop of today of a customer signed up from the route (S7).
final newCustomerStopRepositoryProvider = Provider<NewCustomerStopRepository>(
  (ref) => DriftRouteRepository(
    ref.watch(databaseProvider),
    now: ref.watch(clockProvider),
  ),
);

/// Whether a customer signed up now can join today's route: the driver has
/// a route of today the server knows (S7).
final todayRouteJoinableProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(newCustomerStopRepositoryProvider).hasTodayRoute(),
);

/// Visits a customer now from its profile: its stop of today, else a new
/// one on today's route (S3).
final visitNowUseCaseProvider = Provider<VisitNowUseCase>(
  (ref) => VisitNowUseCase(
    stops: ref.watch(newCustomerStopRepositoryProvider),
    transaction: ref.watch(transactionRunnerProvider),
    now: ref.watch(clockProvider),
  ),
);

/// The customer search of "Sumar parada" (S4): the Clientes paged search
/// with its own query and pages. Disposed while the search is not shown.
final addStopCustomerListProvider =
    NotifierProvider.autoDispose<
      PaginatedCustomerList,
      PaginatedCustomerListState
    >(PaginatedCustomerList.new);

final reorderDayStopsUseCaseProvider = Provider<ReorderDayStopsUseCase>(
  (ref) => ReorderDayStopsUseCase(
    routeRepo: ref.watch(routeRepositoryProvider),
    transaction: ref.watch(transactionRunnerProvider),
  ),
);

/// A modern Notifier to manage the visible items page limit (Riverpod 3.x compatible)
class RoutePaginationLimit extends Notifier<int> {
  @override
  int build() => 10;

  void increment(int value) {
    state = state + value;
  }

  void reset() {
    state = 10;
  }
}

/// Controls the current page limit for stops list visualization
final routePaginationLimitProvider =
    NotifierProvider<RoutePaginationLimit, int>(RoutePaginationLimit.new);

/// Exposes the complete unpaginated list of stops for the day (ideal for global stats/progress)
final routeAllStopsProvider = StreamProvider<List<RouteStop>>((ref) {
  return ref.watch(routeRepositoryProvider).watchDayStops();
});

/// Exposes the total number of stops available for the day in real-time
final routeTotalStopsCountProvider = StreamProvider<int>((ref) async* {
  yield (await ref.watch(routeAllStopsProvider.future)).length;
});

/// Exposes the reactive list of day stops sliced by the current pagination
/// limit.
///
/// The page is cut from the snapshot of [routeAllStopsProvider] instead of
/// opening a database watcher of its own: the page and the total always come
/// from the same read, and loading the next page while a sync writes does not
/// start another full read that could land before or after the sync's.
final routeDayProvider = StreamProvider<List<RouteStop>>((ref) async* {
  final limit = ref.watch(routePaginationLimitProvider);
  final stops = await ref.watch(routeAllStopsProvider.future);
  yield stops.take(limit).toList();
});

final routeStopByIdProvider = Provider.family<RouteStop?, String>((ref, id) {
  return ref
      .watch(routeAllStopsProvider)
      .value
      ?.where((s) => s.id == id)
      .firstOrNull;
});

/// First pending stop of the day, in the order of [routeAllStopsProvider].
/// A rescheduled stop keeps its place in the list but the driver attends it
/// after the rest, so it is next only when no regular stop is pending.
/// Null when nothing is pending or the list has not loaded yet.
final nextStopProvider = Provider<RouteStop?>((ref) {
  final stops = ref.watch(routeAllStopsProvider).value;
  final pending = stops?.where((s) => s.status == StopStatus.pending);
  return pending?.where((s) => !s.isReplacement).firstOrNull ??
      pending?.firstOrNull;
});

/// The customer search, neighborhood and status the driver narrows the
/// route list to.
class RouteStopFilterNotifier extends Notifier<RouteStopFilter> {
  @override
  RouteStopFilter build() => RouteStopFilter.none;

  void setQuery(String query) => state = state.withQuery(query);

  void setStatus(StopStatus? status) => state = state.withStatus(status);

  void setNeighborhood(String? neighborhood) =>
      state = state.withNeighborhood(neighborhood);

  void clear() => state = RouteStopFilter.none;
}

final routeStopFilterProvider =
    NotifierProvider<RouteStopFilterNotifier, RouteStopFilter>(
      RouteStopFilterNotifier.new,
    );
