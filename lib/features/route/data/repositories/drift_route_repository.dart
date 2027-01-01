import 'package:drift/drift.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/services/table_changes.dart';
import 'package:app/core/services/database_mixins.dart' show uuid;
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/domain/models/customer.address.dart';
import 'package:app/features/customers/domain/models/preference_details.dart';
import 'package:app/features/payments/data/repositories/customer_account.dart';
import 'package:app/features/route/data/repositories/new_customer_stop.repository.dart';
import 'package:app/features/route/data/repositories/route.repository.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/domain/models/stop_time_window.dart';
import 'package:app/features/sales/data/database/record_status.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/visits/domain/models/visit_outcome.dart';
import 'package:app/features/visits/domain/models/visit_summary.dart';
import 'package:app/features/visits/domain/reschedule_time.dart';

class DriftRouteRepository
    implements RouteRepository, NewCustomerStopRepository {
  DriftRouteRepository(AppDatabase db, {DateTime Function()? now})
    : _db = db,
      _now = now ?? DateTime.now,
      _queue = DriftPendingChangeRepository(db),
      _account = CustomerAccount(db);

  final AppDatabase _db;

  /// Decides which route is today's.
  final DateTime Function() _now;
  final PendingChangeRepository _queue;
  final CustomerAccount _account;

  @override
  Stream<List<RouteStop>> watchDayStops() {
    final todayStr = _dateOnly(_now());

    final q =
        _db.select(_db.routeStopTable).join([
          innerJoin(
            _db.routeTable,
            _db.routeTable.routeId.equalsExp(_db.routeStopTable.routeId),
          ),
          innerJoin(
            _db.customerTable,
            _db.customerTable.customerId.equalsExp(
              _db.routeStopTable.customerId,
            ),
          ),
          _account.balanceJoin(_db.routeStopTable.customerId),
        ])..where(
          _db.routeTable.route_date.equals(todayStr) &
              _db.routeTable.enabled.equals(true) &
              _db.routeStopTable.enabled.equals(true) &
              (_db.customerTable.enabled.equals(true) | _closedStop()),
        );

    // The joined query alone would not re-emit when a visit or one of its
    // records changes, so any of these tables triggers a fresh read.
    final changes = watchTables(_db, [
      _db.routeStopTable,
      _db.routeTable,
      _db.customerTable,
      _account.watchedTable,
      _db.visitTable,
      _db.visitOutcomeTable,
      _db.saleTable,
      _db.paymentTable,
      _db.containerMovementTable,
      _db.rentalDeliveryTable,
      _db.scheduledVisitTable,
      _db.customerPreferenceTable,
    ]);

    return changes.asyncMap((_) async {
      final rows = await q.get();
      final stops = <RouteStop>[];
      final stopRows = [
        for (final row in rows) row.readTable(_db.routeStopTable),
      ];
      // Only a stop with a time names it: the scheduledAt of a stop
      // without one is a placeholder (S4).
      final scheduledAtById = {
        for (final stop in stopRows)
          if (stop.scheduledTime != null) stop.routeStopId: stop.scheduledAt,
      };
      final rowById = {for (final stop in stopRows) stop.routeStopId: stop};
      final rescheduledToDay = await _dayReschedules([
        for (final stop in stopRows) stop.routeStopId,
      ]);
      // A stop rescheduled later today is replaced by the stop the
      // reschedule added, which takes its place and number (S2): the
      // original is not listed. Only the list hides it; it stays stored,
      // closed and in the route order sent to the server.
      final replacedIds = {
        for (final stop in stopRows)
          if (stop.rescheduledFromStopId case final fromId?)
            if (rowById[fromId] case final from?)
              if (_statusFromDb(from.status) == StopStatus.rescheduled &&
                  !rescheduledToDay.containsKey(fromId))
                fromId,
      };
      final order = _placedOrder(stopRows);
      // The route number of a stop is its rank in its route's order among
      // the listed stops. It ignores the status, so a visited stop keeps
      // the number it had while pending (S3, S5).
      final routeNumberById = <String, int>{};
      final byRoute = <String, List<RouteStopTableData>>{};
      for (final stop in stopRows) {
        if (replacedIds.contains(stop.routeStopId)) continue;
        byRoute.putIfAbsent(stop.routeId, () => []).add(stop);
      }
      for (final routeStops in byRoute.values) {
        routeStops.sort(order);
        for (var i = 0; i < routeStops.length; i++) {
          routeNumberById[routeStops[i].routeStopId] = i + 1;
        }
      }
      final rescheduledToById = {
        for (final stop in stopRows)
          if (stop.rescheduledFromStopId != null)
            stop.rescheduledFromStopId!: stop.scheduledAt,
      };
      final visits = await _visitSummaries([
        for (final stop in stopRows) stop.routeStopId,
      ]);
      final timeWindows = await _timeWindows({
        for (final stop in stopRows) stop.customerId,
      }, weekdayOf: todayStr);

      for (final row in rows) {
        final stopRow = row.readTable(_db.routeStopTable);
        if (replacedIds.contains(stopRow.routeStopId)) continue;
        final custRow = row.readTable(_db.customerTable);

        final addrRow = await _stopAddress(
          custRow.customerId,
          stopRow.customerAddressId,
        );

        final addresses = addrRow != null
            ? [
                CustomerAddress(
                  id: addrRow.addressId,
                  street: addrRow.street,
                  apartment: addrRow.apartment,
                  floor: addrRow.floor,
                  visualReference: addrRow.visualReference,
                  isPrimary: addrRow.isPrimary,
                  latitude: addrRow.latitude,
                  longitude: addrRow.longitude,
                  neighborhood: addrRow.neighborhood,
                ),
              ]
            : const <CustomerAddress>[];

        // A stop rescheduled from a requested one keeps showing the request:
        // the server owns the mark, so it is read from the original instead
        // of being copied onto the new stop.
        RouteStopTableData? requestedRow = stopRow;
        final seen = <String>{};
        while (requestedRow != null &&
            !requestedRow.isRequested &&
            seen.add(requestedRow.routeStopId)) {
          requestedRow = rowById[requestedRow.rescheduledFromStopId];
        }
        final isRequested = requestedRow?.isRequested ?? false;

        // Same for the cover: a stop rescheduled from a covered one is still
        // a cover of the same owner driver.
        RouteStopTableData? coverRow = stopRow;
        final seenCover = <String>{};
        while (coverRow != null &&
            !coverRow.isCover &&
            seenCover.add(coverRow.routeStopId)) {
          coverRow = rowById[coverRow.rescheduledFromStopId];
        }
        final isCover = coverRow?.isCover ?? false;

        final currentBalance = _account.balanceIn(row);
        final debtAmount = currentBalance > 0 ? currentBalance : 0;

        stops.add(
          RouteStop(
            id: stopRow.routeStopId,
            customer: Customer(
              id: custRow.customerId,
              name: custRow.name,
              number: custRow.serverId,
              phone: custRow.phone,
              addresses: addresses,
              preferences: const [],
              debtAmount: debtAmount,
              productLabels: const [],
            ),
            // The server reports a stop rescheduled to another day by its
            // visit (finished): the local scheduled visit keeps the mark.
            status: rescheduledToDay.containsKey(stopRow.routeStopId)
                ? StopStatus.rescheduled
                : _statusFromDb(stopRow.status),
            scheduledAt: stopRow.scheduledAt,
            hasScheduledTime: stopRow.scheduledTime != null,
            rescheduledFromStopId: stopRow.rescheduledFromStopId,
            rescheduledFromAt: scheduledAtById[stopRow.rescheduledFromStopId],
            rescheduledToAt: rescheduledToById[stopRow.routeStopId],
            rescheduledFromDate: stopRow.rescheduledFromDate,
            rescheduledToDay: rescheduledToDay[stopRow.routeStopId],
            visit: visits[stopRow.routeStopId],
            isRequested: isRequested,
            note: isRequested ? requestedRow!.note : null,
            isCover: isCover,
            coveredDriverName: isCover ? coverRow!.coveredDriverName : null,
            addedByDriver: stopRow.addedByDriver,
            timeWindow: timeWindows[custRow.customerId],
            routeNumber: routeNumberById[stopRow.routeStopId],
          ),
        );
      }

      // Pending-first in the route order: position (stops without one
      // last), then the time, then the local sequence, then id; the driver
      // walks the route order and the time is only informative. Closed
      // stops follow, also in the route order (L14 supersedes the
      // visit-order choice of S5: the driver guides himself by the route
      // number, so 1, 3, 2 visited still list 1, 2, 3). The order must be
      // total: List.sort is not stable and the query has no ORDER BY, so
      // stops sharing a time would otherwise reshuffle on every emission,
      // and the paginated list would repeat some stops and skip others.
      stops.sort((a, b) {
        // A rescheduled stop not yet attended lists with the visited ones,
        // in route order: the driver attends it after the rest (L10, L13).
        final aPending = a.countsAsPending;
        final bPending = b.countsAsPending;
        if (aPending != bPending) return aPending ? -1 : 1;
        return order(rowById[a.id]!, rowById[b.id]!);
      });

      return stops;
    });
  }

  /// The address the stop is planned at: its own one while it exists and
  /// is enabled, else the customer's enabled primary address.
  Future<CustomerAddressTableData?> _stopAddress(
    String customerId,
    String? stopAddressId,
  ) async {
    if (stopAddressId != null) {
      final own =
          await (_db.select(_db.customerAddressTable)..where(
                (t) =>
                    t.addressId.equals(stopAddressId) & t.enabled.equals(true),
              ))
              .getSingleOrNull();
      if (own != null) return own;
    }
    return (_db.select(_db.customerAddressTable)..where(
          (t) =>
              t.customerId.equals(customerId) &
              t.isPrimary.equals(true) &
              t.enabled.equals(true),
        ))
        .getSingleOrNull();
  }

  /// Whether the joined stop is closed: no longer pending or with a recorded
  /// visit. Disabling a customer hides only its open stops, so the work done
  /// today stays on the route and in its counters.
  Expression<bool> _closedStop() {
    final visits = _db.select(_db.visitTable)
      ..where((v) => v.routeStopId.equalsExp(_db.routeStopTable.routeStopId));
    return _db.routeStopTable.status.equals(StopStatus.pending.name).not() |
        existsQuery(visits);
  }

  /// The summary of each stop in [stopIds] with a recorded visit. Sales,
  /// payments and container movements of a visit carry its stop's id.
  Future<Map<String, VisitSummary>> _visitSummaries(
    List<String> stopIds,
  ) async {
    if (stopIds.isEmpty) return const {};

    final visitRows =
        await (_db.select(_db.visitTable).join([
                leftOuterJoin(
                  _db.visitOutcomeTable,
                  _db.visitOutcomeTable.id.equalsExp(_db.visitTable.outcomeId),
                ),
              ])
              ..where(_db.visitTable.routeStopId.isIn(stopIds))
              ..orderBy([OrderingTerm.asc(_db.visitTable.arrived_at)]))
            .get();
    // The latest visit of a stop decides its outcome.
    final latest = <String, VisitTableData>{};
    final outcomes = <String, VisitOutcome?>{};
    for (final row in visitRows) {
      final visit = row.readTable(_db.visitTable);
      final outcome = row.readTableOrNull(_db.visitOutcomeTable);
      latest[visit.routeStopId] = visit;
      outcomes[visit.routeStopId] = outcome == null
          ? null
          : VisitOutcome(
              id: outcome.id,
              code: outcome.code,
              name: outcome.name,
              triggersReschedule: outcome.triggersReschedule,
            );
    }
    if (outcomes.isEmpty) return const {};
    final visited = outcomes.keys.toList();

    // Cancelled sales and payments no longer count.
    final sales =
        await (_db.select(_db.saleTable)
              ..where(
                (t) =>
                    t.visitId.isIn(visited) &
                    t.status.equals(RecordStatus.confirmed),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.saleDate)]))
            .get();
    // Cancelled deliveries tell a visit whose sales were all cancelled from
    // one closed without outcome for another reason.
    final cancelledSales =
        await (_db.select(_db.saleTable)..where(
              (t) =>
                  t.visitId.isIn(visited) &
                  t.status.equals(RecordStatus.cancelled),
            ))
            .get();
    final cancelledRentalDeliveries = await (_db.select(
      _db.rentalDeliveryTable,
    )..where((t) => t.visitId.isIn(visited) & t.cancelledAt.isNotNull())).get();
    final payments =
        await (_db.select(_db.paymentTable)..where(
              (t) =>
                  t.visitId.isIn(visited) &
                  t.saleId.isNull() &
                  t.status.equals(RecordStatus.confirmed),
            ))
            .get();
    final movements = await (_db.select(
      _db.containerMovementTable,
    )..where((t) => t.visitId.isIn(visited))).get();
    // A cancelled rental delivery no longer counts. With RENTAL_DELIVERIES
    // off there are none, so no flag check is needed.
    final rentalDeliveries = await (_db.select(
      _db.rentalDeliveryTable,
    )..where((t) => t.visitId.isIn(visited) & t.cancelledAt.isNull())).get();

    return {
      for (final stopId in visited)
        stopId: VisitSummary(
          visitId: latest[stopId]!.visitId,
          arrivedAt: latest[stopId]!.arrived_at,
          notes: latest[stopId]!.observations,
          outcome: outcomes[stopId],
          salesTotal: sales
              .where((s) => s.visitId == stopId)
              .fold(0, (sum, s) => sum + s.totalAmount),
          saleMethods: {
            for (final s in sales)
              if (s.visitId == stopId)
                PaymentMethod.values.firstWhere(
                  (m) => m.name == s.paymentMethod,
                  orElse: () => PaymentMethod.cash,
                ),
          }.toList(),
          collected: payments
              .where((p) => p.visitId == stopId)
              .fold(0, (sum, p) => sum + p.amount),
          returned: movements
              .where((m) => m.visitId == stopId)
              .fold(0, (sum, m) => sum + m.returnedQuantity),
          rentalDeliveries: rentalDeliveries
              .where((d) => d.visitId == stopId)
              .length,
          cancelledDeliveries:
              cancelledSales.where((s) => s.visitId == stopId).length +
              cancelledRentalDeliveries
                  .where((d) => d.visitId == stopId)
                  .length,
        ),
    };
  }

  @override
  Future<void> markStop(String id, StopStatus status) async {
    final now = DateTime.now();
    final updated =
        await (_db.update(
          _db.routeStopTable,
        )..where((t) => t.routeStopId.equals(id))).write(
          RouteStopTableCompanion(
            status: Value(status.name),
            visitedAt: status == StopStatus.pending
                ? const Value.absent()
                : Value(now),
            lastModifiedDate: Value(now),
          ),
        );
    if (updated == 0) return;

    await _queue.enqueue(
      entity: PendingEntity.routeStop,
      entityId: id,
      action: PendingAction.update,
      payload: {
        'routeStopId': id,
        'status': status.name,
        'visitedAt': status == StopStatus.pending
            ? null
            : now.toIso8601String(),
      },
    );
  }

  /// Without [at] the new stop has no time (field-test-6 S4, L4): its
  /// scheduledAt, which Drift requires, is the route day at midnight, the
  /// same value a stop pulled without a time gets, so no invented time is
  /// ever shown (hasScheduledTime is false). It needs no position or
  /// sequence of its own to sit right after the original, as the server
  /// puts it: the route order places a stop without a position right after
  /// the stop it was rescheduled from.
  @override
  Future<String> rescheduleStop(String stopId, DateTime? at) async {
    final original = await (_db.select(
      _db.routeStopTable,
    )..where((t) => t.routeStopId.equals(stopId))).getSingle();
    await markStop(stopId, StopStatus.rescheduled);

    final maxSequence = _db.routeStopTable.sequence.max();
    final last =
        await (_db.selectOnly(_db.routeStopTable)
              ..addColumns([maxSequence])
              ..where(_db.routeStopTable.routeId.equals(original.routeId)))
            .map((r) => r.read(maxSequence))
            .getSingle();
    final time = at == null
        ? null
        : '${at.hour.toString().padLeft(2, '0')}:'
              '${at.minute.toString().padLeft(2, '0')}:00';
    final day = original.scheduledAt;
    final created = await _db
        .into(_db.routeStopTable)
        .insertReturning(
          RouteStopTableCompanion.insert(
            routeId: original.routeId,
            customerId: original.customerId,
            customerAddressId: Value(original.customerAddressId),
            sequence: (last ?? 0) + 1,
            scheduledAt: at ?? DateTime(day.year, day.month, day.day),
            scheduledTime: Value(time),
            rescheduledFromStopId: Value(stopId),
          ),
        );

    await _queue.enqueue(
      entity: PendingEntity.routeStop,
      entityId: created.routeStopId,
      action: PendingAction.insert,
      payload: {
        'routeStopId': created.routeStopId,
        'rescheduledFromStopId': stopId,
        'scheduledTime': time,
      },
    );
    return created.routeStopId;
  }

  @override
  Future<String> rescheduleStopToDay(String stopId, DayReschedule to) async {
    await markStop(stopId, StopStatus.rescheduled);
    final time = to.hasTime
        ? '${to.hour.toString().padLeft(2, '0')}:'
              '${to.minute.toString().padLeft(2, '0')}:00'
        : null;
    final day = DateTime(to.day.year, to.day.month, to.day.day);
    final created = await _db
        .into(_db.scheduledVisitTable)
        .insertReturning(
          ScheduledVisitTableCompanion.insert(
            rescheduledFromStopId: stopId,
            date: day,
            scheduledTime: Value(time),
          ),
        );
    await _queue.enqueue(
      entity: PendingEntity.scheduledVisit,
      entityId: created.scheduledVisitId,
      action: PendingAction.insert,
      payload: {
        'rescheduledFromStopId': stopId,
        'date': _dateOnly(day),
        'scheduledTime': time,
      },
    );
    return created.scheduledVisitId;
  }

  /// The window each of [customerIds] prefers on the weekday of the route
  /// date [weekdayOf] (`yyyy-MM-dd`), by customer id (S7). Only enabled
  /// windows with a start and an end count; with several that day, the one
  /// starting first.
  Future<Map<String, StopTimeWindow>> _timeWindows(
    Set<String> customerIds, {
    required String weekdayOf,
  }) async {
    if (customerIds.isEmpty) return const {};
    // Preferences count days from Sunday (0), Dart from Monday (1) to
    // Sunday (7).
    final dayOfWeek = DateTime.parse(weekdayOf).weekday % 7;
    final rows =
        await (_db.select(_db.customerPreferenceTable)..where(
              (t) =>
                  t.customerId.isIn(customerIds) &
                  t.dayOfWeek.equals(dayOfWeek) &
                  t.enabled.equals(true),
            ))
            .get();
    final windows = <String, StopTimeWindow>{};
    for (final row in rows) {
      final start = PreferenceDetails.hhmm(row.timeWindowStart);
      final end = PreferenceDetails.hhmm(row.timeWindowEnd);
      if (start == null || end == null || start == PreferenceDetails.noStart) {
        continue;
      }
      final current = windows[row.customerId];
      if (current == null || start.compareTo(current.start) < 0) {
        windows[row.customerId] = StopTimeWindow(start: start, end: end);
      }
    }
    return windows;
  }

  /// The other day each of [stopIds] was rescheduled to, by stop id.
  Future<Map<String, DayReschedule>> _dayReschedules(
    List<String> stopIds,
  ) async {
    if (stopIds.isEmpty) return const {};
    final rows =
        await (_db.select(_db.scheduledVisitTable)..where(
              (t) =>
                  t.rescheduledFromStopId.isIn(stopIds) &
                  t.enabled.equals(true),
            ))
            .get();
    return {
      for (final row in rows)
        row.rescheduledFromStopId: _dayReschedule(row.date, row.scheduledTime),
    };
  }

  static DayReschedule _dayReschedule(DateTime date, String? time) {
    if (time == null) return DayReschedule(date);
    final parts = time.split(':');
    return DayReschedule(
      date,
      hour: int.parse(parts[0]),
      minute: int.parse(parts[1]),
    );
  }

  @override
  Future<void> reorderDayStops(
    List<String> orderedStopIds, {
    bool applyToTemplate = false,
  }) async {
    final listed = await (_db.select(
      _db.routeStopTable,
    )..where((t) => t.routeStopId.isIn(orderedStopIds))).get();
    final rank = {
      for (var i = 0; i < orderedStopIds.length; i++) orderedStopIds[i]: i,
    };
    final routeIds = {for (final s in listed) s.routeId};
    for (final routeId in routeIds) {
      final stops =
          await (_db.select(_db.routeStopTable)..where(
                (t) => t.routeId.equals(routeId) & t.enabled.equals(true),
              ))
              .get();
      final order = _placedOrder(stops);
      stops.sort(order);
      // Closed stops keep their rank (S4, L4): the driver's order only
      // redistributes the ranks of the open stops, the listed ones first in
      // the driver's order, the unlisted ones after them in their current
      // order.
      final open =
          stops.where((s) => s.status == StopStatus.pending.name).toList()
            ..sort((a, b) {
              final aRank = rank[a.routeStopId];
              final bRank = rank[b.routeStopId];
              if (aRank != null || bRank != null) {
                if (aRank == null) return 1;
                if (bRank == null) return -1;
                return aRank.compareTo(bRank);
              }
              return order(a, b);
            });
      final openInOrder = open.iterator;
      for (var i = 0; i < stops.length; i++) {
        if (stops[i].status == StopStatus.pending.name) {
          openInOrder.moveNext();
          stops[i] = openInOrder.current;
        }
      }
      for (var i = 0; i < stops.length; i++) {
        await (_db.update(_db.routeStopTable)
              ..where((t) => t.routeStopId.equals(stops[i].routeStopId)))
            .write(RouteStopTableCompanion(position: Value(i + 1)));
      }
      await _queue.enqueue(
        entity: PendingEntity.routeStopOrder,
        entityId: routeId,
        action: PendingAction.update,
        // The snapshot keeps its uuid, so a retry is the same record
        // for the server.
        payload: {
          'uuid': uuid.v4(),
          'stops': [for (final s in stops) s.routeStopId],
          'applyToTemplate': applyToTemplate,
        },
      );
    }
  }

  @override
  Future<bool> hasTodayRoute() async =>
      (await _todayRoutesOnServer()).isNotEmpty;

  @override
  Future<String?> todayStopIdOf(String customerId) async {
    final rows =
        await (_db.select(_db.routeStopTable).join([
                innerJoin(
                  _db.routeTable,
                  _db.routeTable.routeId.equalsExp(_db.routeStopTable.routeId),
                ),
              ])
              ..where(
                _db.routeTable.route_date.equals(_dateOnly(_now())) &
                    _db.routeTable.enabled.equals(true) &
                    _db.routeStopTable.enabled.equals(true) &
                    _db.routeStopTable.customerId.equals(customerId),
              )
              ..orderBy([OrderingTerm.asc(_db.routeStopTable.sequence)]))
            .map((r) => r.readTable(_db.routeStopTable))
            .get();
    final stop =
        rows.where((s) => s.status == StopStatus.pending.name).firstOrNull ??
        rows.firstOrNull;
    return stop?.routeStopId;
  }

  /// The enabled routes of today the server already has: only those can
  /// take a stop the app creates (L10 sends the route's server id).
  Future<List<RouteTableData>> _todayRoutesOnServer() =>
      (_db.select(_db.routeTable)
            ..where(
              (t) =>
                  t.route_date.equals(_dateOnly(_now())) &
                  t.enabled.equals(true) &
                  t.serverId.isNotNull(),
            )
            ..orderBy([(t) => OrderingTerm.asc(t.serverId)]))
          .get();

  @override
  Future<String?> addNewCustomerStop(String customerId, DateTime at) async {
    final routes = await _todayRoutesOnServer();
    if (routes.isEmpty) return null;

    final stops =
        await (_db.select(_db.routeStopTable)..where(
              (t) =>
                  t.routeId.isIn([for (final r in routes) r.routeId]) &
                  t.enabled.equals(true),
            ))
            .get();
    final closedLast = await _closedLast(stops);
    final anchor =
        await _openVisitStop(stops, after: closedLast?.$2) ?? closedLast?.$1;
    final routeId = anchor?.routeId ?? routes.first.routeId;
    final routeStops = stops.where((s) => s.routeId == routeId).toList();
    routeStops.sort(_placedOrder(routeStops));

    final maxSequence = _db.routeStopTable.sequence.max();
    final last =
        await (_db.selectOnly(_db.routeStopTable)
              ..addColumns([maxSequence])
              ..where(_db.routeStopTable.routeId.equals(routeId)))
            .map((r) => r.read(maxSequence))
            .getSingle();
    final primary =
        await (_db.select(_db.customerAddressTable)..where(
              (t) =>
                  t.customerId.equals(customerId) &
                  t.isPrimary.equals(true) &
                  t.enabled.equals(true),
            ))
            .getSingleOrNull();
    final time =
        '${at.hour.toString().padLeft(2, '0')}:'
        '${at.minute.toString().padLeft(2, '0')}:00';
    final created = await _db
        .into(_db.routeStopTable)
        .insertReturning(
          RouteStopTableCompanion.insert(
            routeId: routeId,
            customerId: customerId,
            customerAddressId: Value(primary?.addressId),
            sequence: (last ?? 0) + 1,
            scheduledAt: at,
            scheduledTime: Value(time),
            addedByDriver: const Value(true),
          ),
        );
    await _queue.enqueue(
      entity: PendingEntity.routeStop,
      entityId: created.routeStopId,
      action: PendingAction.insert,
      payload: {
        'routeStopId': created.routeStopId,
        'customerId': customerId,
        'scheduledTime': time,
      },
    );

    // Right after the stop being attended, else the stop closed last; the
    // pending stops before it in the route stay before the new one. The route order then shifts the rest
    // and is queued with the new stop in place (L10).
    var anchorIndex = anchor == null ? -1 : routeStops.indexOf(anchor);
    // A same-day reschedule stands in its original's place (S2): the stops
    // that replace the anchor, which the order puts right after it, stay
    // before the new stop.
    if (anchor != null) {
      final chain = {anchor.routeStopId};
      while (anchorIndex + 1 < routeStops.length &&
          chain.contains(routeStops[anchorIndex + 1].rescheduledFromStopId)) {
        anchorIndex++;
        chain.add(routeStops[anchorIndex].routeStopId);
      }
    }
    final pending = [
      for (var i = 0; i < routeStops.length; i++)
        if (routeStops[i].status == StopStatus.pending.name)
          (i, routeStops[i].routeStopId),
    ];
    await reorderDayStops([
      for (final (i, id) in pending)
        if (i <= anchorIndex) id,
      created.routeStopId,
      for (final (i, id) in pending)
        if (i > anchorIndex) id,
    ]);
    return created.routeStopId;
  }

  /// The stop of [stops] whose visit is open (T8 A2): still pending, with
  /// no visit recorded (it is recorded when the visit closes) and something
  /// already recorded in it (a sale, a payment, a rental delivery, a
  /// container movement, a balance correction or a rental quantity change
  /// carrying the stop's id). The latest activity wins when there are
  /// several; null when there is none. Only activity after [after] (the
  /// close of the stop closed last) counts: a record left on a stop whose
  /// visit was never closed, followed by visits to other stops, is not the
  /// stop being attended.
  Future<RouteStopTableData?> _openVisitStop(
    List<RouteStopTableData> stops, {
    DateTime? after,
  }) async {
    final pending = {
      for (final s in stops)
        if (s.status == StopStatus.pending.name) s.routeStopId: s,
    };
    if (pending.isEmpty) return null;
    final ids = pending.keys.toList();
    final marks = List.filled(ids.length, '?').join(', ');
    final rows = await _db
        .customSelect(
          'WITH activity(stop_id, at) AS ('
          'SELECT visit_id, created_at FROM sales '
          'UNION ALL SELECT visit_id, created_at FROM payments '
          'UNION ALL SELECT visit_id, created_at FROM rental_deliveries '
          'UNION ALL SELECT visit_id, created_at FROM container_movements '
          'UNION ALL SELECT visit_id, created_at FROM balance_corrections '
          'UNION ALL SELECT visit_id, created_at '
          'FROM customer_rental_quantity_changes) '
          'SELECT a.stop_id AS id, MAX(a.at) AS last_at FROM activity a '
          'WHERE a.stop_id IN ($marks) AND NOT EXISTS '
          '(SELECT 1 FROM visits v WHERE v.route_stop_id = a.stop_id) '
          'GROUP BY a.stop_id '
          '${after == null ? '' : 'HAVING MAX(a.at) > ? '}'
          'ORDER BY last_at DESC LIMIT 1',
          variables: [
            for (final id in ids) Variable.withString(id),
            if (after != null) Variable.withDateTime(after),
          ],
        )
        .get();
    return rows.isEmpty ? null : pending[rows.first.read<String>('id')];
  }

  /// The stop of [stops] closed most recently: the same close time the
  /// route lists closed stops by (S5), the stop's own one or else its
  /// latest visit's arrival, with that time. Null when none is closed.
  Future<(RouteStopTableData, DateTime)?> _closedLast(
    List<RouteStopTableData> stops,
  ) async {
    if (stops.isEmpty) return null;
    final visits =
        await (_db.select(_db.visitTable)..where(
              (t) => t.routeStopId.isIn([for (final s in stops) s.routeStopId]),
            ))
            .get();
    final visitedAt = <String, DateTime>{};
    for (final v in visits) {
      final current = visitedAt[v.routeStopId];
      if (current == null || v.arrived_at.isAfter(current)) {
        visitedAt[v.routeStopId] = v.arrived_at;
      }
    }
    RouteStopTableData? latest;
    DateTime? latestAt;
    for (final stop in stops) {
      final closed =
          stop.status != StopStatus.pending.name ||
          visitedAt.containsKey(stop.routeStopId);
      final closedAt = stop.visitedAt ?? visitedAt[stop.routeStopId];
      if (!closed || closedAt == null) continue;
      if (latestAt == null || closedAt.isAfter(latestAt)) {
        latest = stop;
        latestAt = closedAt;
      }
    }
    return latest == null ? null : (latest, latestAt!);
  }

  /// The route order of [rows] that keeps a reschedule in its place (S2):
  /// a stop rescheduled later today without a position of its own goes
  /// right after the stop it was rescheduled from (following the chain up
  /// to the first stop with a position, or its root), instead of last.
  /// The others follow [_routeOrder]. Once a reorder gives the new stop a
  /// position, that position decides, so a stop the driver moved stays
  /// where he put it.
  static Comparator<RouteStopTableData> _placedOrder(
    Iterable<RouteStopTableData> rows,
  ) {
    final byId = {for (final r in rows) r.routeStopId: r};
    final anchors = <String, (RouteStopTableData, int)>{};
    (RouteStopTableData, int) anchorOf(RouteStopTableData row) {
      var current = row;
      var depth = 0;
      final seen = {row.routeStopId};
      while (current.position == null) {
        final from = byId[current.rescheduledFromStopId];
        if (from == null ||
            from.routeId != current.routeId ||
            !seen.add(from.routeStopId)) {
          break;
        }
        current = from;
        depth++;
      }
      return (current, depth);
    }

    return (a, b) {
      final (aAnchor, aDepth) = anchors.putIfAbsent(
        a.routeStopId,
        () => anchorOf(a),
      );
      final (bAnchor, bDepth) = anchors.putIfAbsent(
        b.routeStopId,
        () => anchorOf(b),
      );
      if (aAnchor.routeStopId != bAnchor.routeStopId) {
        return _routeOrder(aAnchor, bAnchor);
      }
      if (aDepth != bDepth) return aDepth.compareTo(bDepth);
      return _routeOrder(a, b);
    };
  }

  /// The route order without the pending-first rule: position (stops
  /// without one last), then time (stops without one last), then download
  /// order, then id.
  static int _routeOrder(RouteStopTableData a, RouteStopTableData b) {
    final aPosition = a.position;
    final bPosition = b.position;
    if (aPosition != bPosition) {
      if (aPosition == null) return 1;
      if (bPosition == null) return -1;
      return aPosition.compareTo(bPosition);
    }
    final aTimed = a.scheduledTime != null;
    if (aTimed != (b.scheduledTime != null)) return aTimed ? -1 : 1;
    final byTime = a.scheduledAt.compareTo(b.scheduledAt);
    if (byTime != 0) return byTime;
    final bySequence = a.sequence.compareTo(b.sequence);
    if (bySequence != 0) return bySequence;
    return a.routeStopId.compareTo(b.routeStopId);
  }

  static String _dateOnly(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static StopStatus _statusFromDb(String text) => StopStatus.values.firstWhere(
    (s) => s.name == text,
    orElse: () => StopStatus.pending,
  );
}
