import 'package:drift/drift.dart';
import 'package:app/core/services/database_mixins.dart';
import 'route.table.dart';
import 'package:app/features/customers/data/database/customer.table.dart';
import 'package:app/features/customers/data/database/customer.address.table.dart';

class RouteStopTable extends Table with Timestamps {
  @override
  String get tableName => 'route_stops';

  late final routeStopId = text().clientDefault(() => uuid.v4())();
  late final routeId = text().references(
    RouteTable,
    #routeId,
    onDelete: KeyAction.cascade,
  )();
  late final customerId = text().references(
    CustomerTable,
    #customerId,
    onDelete: KeyAction.restrict,
  )();
  late final customerAddressId = text().nullable().references(
    CustomerAddressTable,
    #addressId,
    onDelete: KeyAction.setNull,
  )();

  /// Local tie-break: the order the stops were downloaded or created in.
  late final sequence = integer()();

  /// The stop's place in the route, set by the server (the admin's order or
  /// the driver's reorder of the day). Null on stops older than route order;
  /// those go after the positioned ones.
  late final position = integer().nullable()();
  late final status = text().withDefault(const Constant('pending'))();
  late final scheduledAt = dateTime()();
  late final visitedAt = dateTime().nullable()();
  late final scheduledTime = text().nullable()(); // 'HH:MM:SS'
  late final rescheduledFromStopId = text().nullable()();

  /// Day of the route the stop was rescheduled from, set by the server when
  /// it came from another day; its original stop is not on the device.
  late final rescheduledFromDate = dateTime().nullable()();

  /// Set by the server when the stop carries a visit the admin scheduled.
  late final isRequested = boolean().withDefault(const Constant(false))();

  /// The admin's note for a requested visit.
  late final note = text().nullable()();
  late final scheduledVisitId = integer().nullable()();

  /// Set by the server when the stop was moved to this route to cover
  /// another driver; the customer keeps its owner.
  late final isCover = boolean().withDefault(const Constant(false))();

  /// The owner driver's display name of a covered stop.
  late final coveredDriverName = text().nullable()();

  /// True for a stop the driver added to today's route from the app (S5):
  /// created by the app (a client uuid) and not a reschedule. Display only.
  late final addedByDriver = boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {routeStopId};
}
