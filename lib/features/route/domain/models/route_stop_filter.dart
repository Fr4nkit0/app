import 'package:flutter/foundation.dart';

import 'package:app/core/utils/string_utils.dart';
import 'package:app/features/customers/domain/customer_search.dart';
import 'package:app/features/customers/domain/models/customer_number.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';

/// What the driver narrows the day's route to: a text matched against the
/// customer's name, phone or address reference, one neighborhood and one stop status. Each part is
/// optional and they combine.
@immutable
class RouteStopFilter {
  const RouteStopFilter({this.query = '', this.neighborhood, this.status});

  static const none = RouteStopFilter();

  final String query;

  /// Only stops with an address in this neighborhood; null keeps all.
  final String? neighborhood;

  /// Only stops in this status; null keeps every status.
  final StopStatus? status;

  /// Whether the filter leaves any stop out.
  bool get isActive =>
      query.trim().isNotEmpty || neighborhood != null || status != null;

  RouteStopFilter withQuery(String value) =>
      RouteStopFilter(query: value, neighborhood: neighborhood, status: status);

  RouteStopFilter withNeighborhood(String? value) =>
      RouteStopFilter(query: query, neighborhood: value, status: status);

  RouteStopFilter withStatus(StopStatus? value) =>
      RouteStopFilter(query: query, neighborhood: neighborhood, status: value);

  /// Whether [stop] passes: its status is [status], one of its addresses is
  /// in [neighborhood], and the query is the customer's number (`128` or
  /// `#128`), digits their phone holds (S1), or every query word begins a
  /// word of the customer's name or of an address reference (S2).
  /// Case, accents and spacing are ignored.
  bool matches(RouteStop stop) => _matches(stop, looseName: false);

  bool _matches(RouteStop stop, {required bool looseName}) {
    final wanted = status;
    if (wanted != null && !hasStatus(stop, wanted)) return false;
    final wantedNeighborhood = neighborhood;
    if (wantedNeighborhood != null &&
        !stop.customer.addresses.any(
          (a) =>
              neighborhoodKey(a.neighborhood) ==
              neighborhoodKey(wantedNeighborhood),
        )) {
      return false;
    }
    if (query.trim().isEmpty) return true;
    if (CustomerNumber.matches(query, stop.customer.number)) return true;
    if (CustomerNumber.isExplicit(query)) return false;
    if (CustomerSearch.matchesPhone(query, stop.customer.phone)) return true;
    final name = CustomerSearch.matchTexts(query, [
      stop.customer.name,
      for (final a in stop.customer.addresses) ?a.visualReference,
    ]);
    return name == CustomerMatch.name ||
        (looseName && name == CustomerMatch.loose);
  }

  /// Whether [stop] counts in [status]. A stop is in its own status; the
  /// stop a same-day reschedule added is in the rescheduled one too, since
  /// it stands for the reschedule in place of its original, which is not
  /// listed (S2). So each reschedule counts once there. A pending
  /// replacement counts as visited, not pending (L10).
  /// A stop rescheduled into today from another day is in the rescheduled
  /// one too, pending or visited, besides its own status: it is still to
  /// visit in «Pendientes» until visited, then in «Visitadas» (S11).
  static bool hasStatus(RouteStop stop, StopStatus status) => switch (status) {
    StopStatus.pending => stop.countsAsPending,
    StopStatus.done =>
      stop.status == StopStatus.done || stop.isPendingReplacement,
    StopStatus.rescheduled =>
      stop.status == StopStatus.rescheduled ||
          stop.isReplacement ||
          stop.isFromAnotherDay,
    StopStatus.absent => stop.status == StopStatus.absent,
  };

  /// How many of [stops] each status chip holds, with null for every stop.
  static Map<StopStatus?, int> statusCounts(List<RouteStop> stops) => {
    null: stops.length,
    for (final status in StopStatus.values)
      if (stops.where((s) => hasStatus(s, status)).length case final n
          when n > 0)
        status: n,
  };

  /// The stops of [stops] that pass, in their order.
  /// A name with the query's letters in order inside one of its words
  /// ("mao" in "Mayo") only shows when no stop matches better.
  /// «Visitadas» lists its stops by route number: the list has pending
  /// stops first, and a pending replacement counts as visited, so the
  /// driver reviewing the day sees them in the order he walked (L10).
  List<RouteStop> apply(List<RouteStop> stops) {
    if (!isActive) return stops;
    final strong = stops.where(matches).toList();
    final result = strong.isNotEmpty || query.trim().isEmpty
        ? strong
        : stops.where((s) => _matches(s, looseName: true)).toList();
    return status == StopStatus.done ? _inRouteOrder(result) : result;
  }

  /// [stops] by route number, stops without one last; ties keep their
  /// order (List.sort is not stable).
  static List<RouteStop> _inRouteOrder(List<RouteStop> stops) {
    final indexed = stops.indexed.toList()
      ..sort((a, b) {
        final an = a.$2.routeNumber;
        final bn = b.$2.routeNumber;
        if (an != bn) {
          if (an == null) return 1;
          if (bn == null) return -1;
          return an.compareTo(bn);
        }
        return a.$1.compareTo(b.$1);
      });
    return [for (final (_, stop) in indexed) stop];
  }

  /// The comparable form of a neighborhood name; empty for none.
  static String neighborhoodKey(String? name) => name == null
      ? ''
      : StringUtils.removeDiacritics(name).replaceAll(RegExp(r'\s+'), ' ');

  @override
  bool operator ==(Object other) =>
      other is RouteStopFilter &&
      other.query == query &&
      other.neighborhood == neighborhood &&
      other.status == status;

  @override
  int get hashCode => Object.hash(query, neighborhood, status);
}

/// A neighborhood of the day's route and how many stops it holds.
@immutable
class RouteNeighborhood {
  const RouteNeighborhood(this.name, this.stopCount);

  final String name;
  final int stopCount;

  /// Each neighborhood of [stops] once (spelled as it first appears),
  /// ordered by name, counting a stop once even when several of its
  /// addresses are in it. Blank neighborhoods are left out.
  static List<RouteNeighborhood> of(List<RouteStop> stops) {
    final names = <String, String>{};
    final counts = <String, int>{};
    for (final stop in stops) {
      final keys = <String>{};
      for (final address in stop.customer.addresses) {
        final key = RouteStopFilter.neighborhoodKey(address.neighborhood);
        if (key.isEmpty || !keys.add(key)) continue;
        names.putIfAbsent(key, () => address.neighborhood!.trim());
        counts[key] = (counts[key] ?? 0) + 1;
      }
    }
    final keys = names.keys.toList()..sort();
    return [for (final k in keys) RouteNeighborhood(names[k]!, counts[k]!)];
  }
}
