import 'package:flutter/foundation.dart';

import 'package:app/core/utils/string_utils.dart';
import 'package:app/features/customers/domain/customer_search.dart';
import 'package:app/features/customers/domain/models/customer_number.dart';
import 'package:app/features/folders/domain/models/folder.dart';

/// What the driver narrows a weekday folder to (S12): a text matched
/// against the customer's number, phone, name or address, and one
/// neighborhood. Both are optional and combine; the folder order is kept.
@immutable
class FolderFilter {
  const FolderFilter({this.query = '', this.neighborhood});

  static const none = FolderFilter();

  final String query;

  /// Only customers in this neighborhood; null keeps all.
  final String? neighborhood;

  bool get isActive => query.trim().isNotEmpty || neighborhood != null;

  FolderFilter withQuery(String value) =>
      FolderFilter(query: value, neighborhood: neighborhood);

  FolderFilter withNeighborhood(String? value) =>
      FolderFilter(query: query, neighborhood: value);

  /// This filter for a folder of [customers]: a neighborhood none of them
  /// is in is dropped; the query stays.
  FolderFilter forCustomers(List<FolderCustomer> customers) {
    final wanted = neighborhood;
    if (wanted == null) return this;
    final key = neighborhoodKey(wanted);
    return customers.any((c) => neighborhoodKey(c.neighborhood) == key)
        ? this
        : FolderFilter(query: query);
  }

  /// The customers of [customers] that pass, in their order. A loose name
  /// match ("mao" in "Mayo") only shows when nothing matches better, like
  /// the Ruta search.
  List<FolderCustomer> apply(List<FolderCustomer> customers) {
    if (!isActive) return customers;
    final strong = [
      for (final c in customers)
        if (_matches(c, looseName: false)) c,
    ];
    if (strong.isNotEmpty || query.trim().isEmpty) return strong;
    return [
      for (final c in customers)
        if (_matches(c, looseName: true)) c,
    ];
  }

  bool _matches(FolderCustomer customer, {required bool looseName}) {
    final wanted = neighborhood;
    if (wanted != null &&
        neighborhoodKey(customer.neighborhood) != neighborhoodKey(wanted)) {
      return false;
    }
    if (query.trim().isEmpty) return true;
    if (CustomerNumber.matches(query, customer.serverCustomerId)) return true;
    if (CustomerNumber.isExplicit(query)) return false;
    if (CustomerSearch.matchesPhone(query, customer.phone)) return true;
    final match = CustomerSearch.matchTexts(query, [
      customer.name,
      ?customer.street,
      ?customer.neighborhood,
    ]);
    return match == CustomerMatch.name ||
        (looseName && match == CustomerMatch.loose);
  }

  /// The comparable form of a neighborhood name, ignoring case, accents
  /// and spacing; empty for none.
  static String neighborhoodKey(String? name) => name == null
      ? ''
      : StringUtils.removeDiacritics(
          name.trim(),
        ).replaceAll(RegExp(r'\s+'), ' ');

  @override
  bool operator ==(Object other) =>
      other is FolderFilter &&
      other.query == query &&
      other.neighborhood == neighborhood;

  @override
  int get hashCode => Object.hash(query, neighborhood);
}

/// A neighborhood of a weekday folder and how many customers it holds.
@immutable
class FolderNeighborhood {
  const FolderNeighborhood(this.name, this.customerCount);

  final String name;
  final int customerCount;

  /// Each neighborhood of [customers] once (spelled as it first appears),
  /// ordered by name; blank ones are left out.
  static List<FolderNeighborhood> of(List<FolderCustomer> customers) {
    final names = <String, String>{};
    final counts = <String, int>{};
    for (final customer in customers) {
      final key = FolderFilter.neighborhoodKey(customer.neighborhood);
      if (key.isEmpty) continue;
      names.putIfAbsent(key, () => customer.neighborhood!.trim());
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final keys = names.keys.toList()..sort();
    return [for (final k in keys) FolderNeighborhood(names[k]!, counts[k]!)];
  }
}
