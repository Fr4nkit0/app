import 'package:flutter/foundation.dart';

/// One customer of a weekday folder, at its place in the route order (S6).
@immutable
class FolderCustomer {
  const FolderCustomer({
    required this.serverCustomerId,
    required this.order,
    required this.placed,
    required this.name,
    this.street,
    this.neighborhood,
    this.windowStart,
    this.windowEnd,
    this.localCustomerId,
    this.phone,
    this.debtAmount = 0,
    this.visualReference,
  });

  final int serverCustomerId;

  /// The place in the day's folder, 1..n, as the server orders it: already
  /// the display order, never re-sorted on the device.
  final int order;

  /// False when the office has not placed the customer in the route order
  /// yet; the server lists them last.
  final bool placed;

  final String name;
  final String? street;
  final String? neighborhood;

  /// Start and end of the customer's preferred window, "HH:MM".
  final String? windowStart;
  final String? windowEnd;

  /// The id of the customer on the device; null while it was not
  /// downloaded yet.
  final String? localCustomerId;

  /// The phone of the customer on the device (S10); null while it was not
  /// downloaded yet or when it has none.
  final String? phone;

  /// What the customer on the device owes, as the Ruta card shows it (S13):
  /// the local account balance, 0 when it is not above zero or the
  /// customer was not downloaded yet.
  final int debtAmount;

  /// The visual reference of the device customer's enabled primary address
  /// ("Portón verde", S13); null without one.
  final String? visualReference;
}

/// Who last changed a folder's order, and when.
@immutable
class FolderLastChange {
  const FolderLastChange({required this.at, this.by, this.source});

  final DateTime at;
  final String? by;

  /// `app` or `web`.
  final String? source;
}

/// The folder of one weekday: [dayOfWeek] is 1 (Monday) to 6 (Saturday),
/// the same numbers as [DateTime.weekday].
@immutable
class FolderDay {
  const FolderDay({
    required this.dayOfWeek,
    required this.customers,
    this.lastChange,
  });

  final int dayOfWeek;
  final FolderLastChange? lastChange;

  /// In the server's order.
  final List<FolderCustomer> customers;
}

/// The driver's weekly folders as last downloaded.
@immutable
class FolderSnapshot {
  const FolderSnapshot({required this.fetchedAt, required this.days});

  /// When the device downloaded it.
  final DateTime fetchedAt;

  final List<FolderDay> days;

  /// The customers of [dayOfWeek]'s folder in route order; none for a day
  /// the snapshot does not have.
  List<FolderCustomer> customersOf(int dayOfWeek) {
    for (final day in days) {
      if (day.dayOfWeek == dayOfWeek) return day.customers;
    }
    return const [];
  }
}

/// The working days that have a folder, Monday to Saturday.
const folderWeekdays = [
  DateTime.monday,
  DateTime.tuesday,
  DateTime.wednesday,
  DateTime.thursday,
  DateTime.friday,
  DateTime.saturday,
];

/// The folder to show first on [now]: today's, or Monday's on Sunday.
int folderDayOf(DateTime now) =>
    now.weekday == DateTime.sunday ? DateTime.monday : now.weekday;
