import 'package:drift/drift.dart';

import 'package:app/core/services/database_mixins.dart';
import 'route.stop.table.dart';

/// A visit the driver rescheduled to another day. Future routes do not
/// exist on the device: the server keeps the visit and adds its stop to the
/// customer's owner route of that day when it plans it.
class ScheduledVisitTable extends Table with Timestamps {
  @override
  String get tableName => 'scheduled_visits';

  late final scheduledVisitId = text().clientDefault(() => uuid.v4())();

  /// The stop whose visit was rescheduled.
  late final rescheduledFromStopId = text().references(
    RouteStopTable,
    #routeStopId,
    onDelete: KeyAction.cascade,
  )();

  /// The day the visit goes to, at local midnight.
  late final date = dateTime()();

  /// 'HH:MM:SS'; null when the driver chose no time.
  late final scheduledTime = text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {scheduledVisitId};
}
