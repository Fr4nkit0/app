import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/balance_corrections/domain/models/balance_correction.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';
import 'package:app/features/history/data/repositories/downloaded_customer_records.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/domain/models/history_entry.dart';
import 'package:app/features/history/domain/models/history_entry_type.dart';
import 'package:app/features/history/domain/models/history_filter.dart';
import 'package:app/features/history/domain/models/reschedule_target.dart';
import 'package:app/features/history/domain/rental_prepayment_text.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/domain/transfer_date.dart';
import 'package:app/features/rentals/data/repositories/rental_prepayment.repository.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/sales/data/database/record_status.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sync/data/repositories/admin_cancellations.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';

abstract class HistoryRepository {
  /// The records in the local sync queue that [filter] lists, newest
  /// first: the newest [limit] of them, or every one when [limit] is null.
  Stream<List<HistoryEntry>> watchHistory({
    HistoryFilter filter = const HistoryFilter(),
    int? limit,
  });

  /// How many records of each type were queued from [since] on, read again
  /// at every change of the queue; a type with none is left out.
  Stream<Map<HistoryEntryType, int>> watchCountsByType({
    required DateTime Function() since,
  });

  /// The visits, sales, payments, container movements, rental deliveries,
  /// balance corrections and rental prepayments (field-test-8 S3) of
  /// [customerId] stored on the device, merged
  /// with the customer's downloaded server history (S3) where the device's
  /// own copy of a record wins, newest first: the newest [limit] of them,
  /// or every one when [limit] is null.
  Stream<List<CustomerRecord>> watchCustomerRecords(
    String customerId, {
    int? limit,
  });
}

/// Builds the history from the sync queue: each queued change is one record
/// of the driver, and its status is the one the sync engine left on it.
class DriftHistoryRepository implements HistoryRepository {
  DriftHistoryRepository(this._db)
    : _admin = AdminCancellations(_db),
      _downloaded = DownloadedCustomerRecords(_db);

  final AppDatabase _db;
  final AdminCancellations _admin;
  final DownloadedCustomerRecords _downloaded;

  static const _unknownCustomer = 'Cliente desconocido';
  static const _dayRoute = 'Ruta del día';
  static const _dayExpenses = 'Gastos de la jornada';
  static const _folders = 'Carpetas';

  /// How many queue rows a search reads at a time while it fills a page.
  static const _searchBatch = 100;

  @override
  Stream<List<HistoryEntry>> watchHistory({
    HistoryFilter filter = const HistoryFilter(),
    int? limit,
  }) {
    if (filter.hasSearch) return _watchSearch(filter, limit);
    final query = _db.select(_db.pendingChangeTable)
      ..where((t) => _listedBy(t, filter))
      ..orderBy([(t) => OrderingTerm.desc(t.pendingChangeId)]);
    if (limit != null) query.limit(limit);
    return query.watch().asyncMap(_toEntries);
  }

  /// The searched text is in names and descriptions the device builds, not
  /// in columns, so the queue is read newest first a batch at a time, by
  /// keyset, until the page is full.
  Stream<List<HistoryEntry>> _watchSearch(
    HistoryFilter filter,
    int? limit,
  ) async* {
    yield await _search(filter, limit);
    await for (final _ in _db.tableUpdates(
      TableUpdateQuery.onTable(_db.pendingChangeTable),
    )) {
      yield await _search(filter, limit);
    }
  }

  Future<List<HistoryEntry>> _search(HistoryFilter filter, int? limit) async {
    final found = <HistoryEntry>[];
    int? before;
    while (true) {
      final query = _db.select(_db.pendingChangeTable)
        ..where(
          (t) =>
              _listedBy(t, filter) &
              (before == null
                  ? const Constant(true)
                  : t.pendingChangeId.isSmallerThanValue(before)),
        )
        ..orderBy([(t) => OrderingTerm.desc(t.pendingChangeId)])
        ..limit(_searchBatch);
      final rows = await query.get();
      found.addAll((await _toEntries(rows)).where(filter.matchesSearch));
      if (limit != null && found.length >= limit) {
        return found.take(limit).toList();
      }
      if (rows.length < _searchBatch) return found;
      before = rows.last.pendingChangeId;
    }
  }

  /// The queue rows [filter] lists, except its search text.
  Expression<bool> _listedBy($PendingChangeTableTable t, HistoryFilter filter) {
    var listed = _notVisitedStopUpdate(t);
    if (filter.hideDismissed) {
      listed &= t.status.isNotValue(PendingStatus.dismissed.wireName);
    }
    if (filter.issuesOnly) {
      listed &= t.status.isIn([
        PendingStatus.rejected.wireName,
        PendingStatus.outdated.wireName,
      ]);
    }
    if (filter.type case final type?) {
      listed &= t.entity.isIn([
        for (final entity in PendingEntity.values)
          if (_typeOf(entity) == type) entity.wireName,
      ]);
    }
    return listed;
  }

  /// Closing a visit also queues a stop update; the visit row already says
  /// what happened at that stop, so the update is not listed.
  Expression<bool> _notVisitedStopUpdate($PendingChangeTableTable t) {
    final queuedVisits = _db.selectOnly(_db.pendingChangeTable)
      ..addColumns([_db.pendingChangeTable.entityId])
      ..where(
        _db.pendingChangeTable.entity.equals(PendingEntity.visit.wireName),
      );
    final visitedStops = _db.selectOnly(_db.visitTable)
      ..addColumns([_db.visitTable.routeStopId])
      ..where(_db.visitTable.visitId.isInQuery(queuedVisits));
    return (t.entity.equals(PendingEntity.routeStop.wireName) &
            t.action.equals(PendingAction.update.wireName) &
            t.entityId.isInQuery(visitedStops))
        .not();
  }

  @override
  Stream<Map<HistoryEntryType, int>> watchCountsByType({
    required DateTime Function() since,
  }) async* {
    yield await _countsByType(since());
    await for (final _ in _db.tableUpdates(
      TableUpdateQuery.onTable(_db.pendingChangeTable),
    )) {
      yield await _countsByType(since());
    }
  }

  Future<Map<HistoryEntryType, int>> _countsByType(DateTime since) async {
    final t = _db.pendingChangeTable;
    final count = t.pendingChangeId.count();
    final query = _db.selectOnly(t)
      ..addColumns([t.entity, count])
      ..where(t.createdAt.isBiggerOrEqualValue(since))
      ..groupBy([t.entity]);
    final counts = <HistoryEntryType, int>{};
    for (final row in await query.get()) {
      final type = _typeOf(PendingEntity.fromWire(row.read(t.entity)!));
      final n = row.read(count) ?? 0;
      counts.update(type, (c) => c + n, ifAbsent: () => n);
    }
    return counts;
  }

  /// Reads the record tables themselves, not the sync queue, so records the
  /// bootstrap or a pull stored (with no pending change) are listed too.
  @override
  Stream<List<CustomerRecord>> watchCustomerRecords(
    String customerId, {
    int? limit,
  }) async* {
    yield await _customerRecords(customerId, limit);
    await for (final _ in _db.tableUpdates(
      TableUpdateQuery.onAllTables([
        _db.visitTable,
        _db.saleTable,
        _db.saleItemTable,
        _db.paymentTable,
        _db.containerMovementTable,
        _db.rentalDeliveryTable,
        _db.rentalDeliveryLineTable,
        _db.balanceCorrectionTable,
        _db.rentalPrepaymentTable,
        // A rejected rental delivery stops being cancellable.
        _db.pendingChangeTable,
        _admin.watchedTable,
        // The downloaded server history (S3).
        _db.customerHistoryRecordTable,
        // Where a rescheduled visit was moved to (field-test-7 S2).
        _db.routeStopTable,
        _db.scheduledVisitTable,
      ]),
    )) {
      yield await _customerRecords(customerId, limit);
    }
  }

  /// The newest [limit] records of all kinds are among the newest [limit]
  /// of each kind, so each table is read up to [limit] rows only; the
  /// downloaded history leaves out what the device stores, so its newest
  /// [limit] are enough too.
  Future<List<CustomerRecord>> _customerRecords(
    String customerId,
    int? limit,
  ) async {
    final records = [
      ...await _customerVisits(customerId, limit),
      ...await _customerSales(customerId, limit),
      ...await _customerPayments(customerId, limit),
      ...await _customerMovements(customerId, limit),
      ...await _customerRentalDeliveries(customerId, limit),
      ...await _customerCorrections(customerId, limit),
      ...await _customerRentalPrepayments(customerId, limit),
      ...await _downloaded.newest(customerId, limit),
    ];
    // Records at the same instant keep the order they were read in.
    final readOrder = Map<CustomerRecord, int>.identity()
      ..addAll({for (final (i, r) in records.indexed) r: i});
    records.sort(
      (a, b) => switch (b.date.compareTo(a.date)) {
        0 => readOrder[a]!.compareTo(readOrder[b]!),
        final byDate => byDate,
      },
    );
    return limit == null ? records : records.take(limit).toList();
  }

  Future<List<CustomerRecord>> _customerVisits(
    String customerId,
    int? limit,
  ) async {
    final query = _db.select(_db.visitTable).join([
      leftOuterJoin(
        _db.visitOutcomeTable,
        _db.visitOutcomeTable.id.equalsExp(_db.visitTable.outcomeId),
      ),
    ])..where(_db.visitTable.customerId.equals(customerId));
    if (limit != null) {
      query
        ..orderBy([OrderingTerm.desc(_db.visitTable.arrived_at)])
        ..limit(limit);
    }
    final rows = await query.get();
    final targets = await _rescheduleTargets([
      for (final row in rows)
        if (row.readTableOrNull(_db.visitOutcomeTable)?.triggersReschedule ??
            false)
          row.readTable(_db.visitTable).routeStopId,
    ]);
    return [
      for (final row in rows)
        _visitRecord(
          row.readTable(_db.visitTable),
          row.readTableOrNull(_db.visitOutcomeTable),
          targets,
        ),
    ];
  }

  CustomerRecord _visitRecord(
    VisitTableData visit,
    VisitOutcomeTableData? outcome,
    Map<String, RescheduleTarget> targets,
  ) {
    final reschedules = outcome?.triggersReschedule ?? false;
    return CustomerRecord(
      id: visit.visitId,
      type: CustomerRecordType.visit,
      date: visit.arrived_at,
      stopId: visit.routeStopId,
      outcomeName: outcome?.name,
      outcomeCode: outcome?.code,
      outcomeTriggersReschedule: reschedules,
      rescheduledTo: reschedules ? targets[visit.routeStopId] : null,
      observations: _nonBlank(visit.observations),
    );
  }

  /// Where each of [stopIds] was rescheduled to, by stop id (field-test-7
  /// S2), from the data the reschedule stored: the stop it added later the
  /// same day, or the enabled visit it scheduled for another day, which
  /// wins, as on the route. A stop with neither is left out.
  Future<Map<String, RescheduleTarget>> _rescheduleTargets(
    List<String> stopIds,
  ) async {
    if (stopIds.isEmpty) return const {};
    final replacements = await (_db.select(
      _db.routeStopTable,
    )..where((t) => t.rescheduledFromStopId.isIn(stopIds))).get();
    final otherDays =
        await (_db.select(_db.scheduledVisitTable)..where(
              (t) =>
                  t.rescheduledFromStopId.isIn(stopIds) &
                  t.enabled.equals(true),
            ))
            .get();
    return {
      for (final stop in replacements)
        stop.rescheduledFromStopId!: RescheduleTarget(
          stop.scheduledAt,
          hasTime: stop.scheduledTime != null,
        ),
      for (final visit in otherDays)
        visit.rescheduledFromStopId: _dayTarget(
          visit.date,
          visit.scheduledTime,
        ),
    };
  }

  /// [date] (local midnight) at [time] ('HH:MM:SS'), when given.
  static RescheduleTarget _dayTarget(DateTime date, String? time) {
    if (time == null) return RescheduleTarget(date);
    final [hour, minute, ...] = time.split(':').map(int.parse).toList();
    return RescheduleTarget(
      DateTime(date.year, date.month, date.day, hour, minute),
      hasTime: true,
    );
  }

  Future<List<CustomerRecord>> _customerSales(
    String customerId,
    int? limit,
  ) async {
    final salesQuery = _db.select(_db.saleTable)
      ..where((t) => t.customerId.equals(customerId));
    if (limit != null) {
      salesQuery
        ..orderBy([(t) => OrderingTerm.desc(t.saleDate)])
        ..limit(limit);
    }
    final sales = await salesQuery.get();
    final itemsQuery = _db.select(_db.saleItemTable).join([
      innerJoin(
        _db.productTable,
        _db.productTable.productId.equalsExp(_db.saleItemTable.productId),
      ),
    ])..where(_db.saleItemTable.saleId.isIn(sales.map((s) => s.saleId)));
    final byAdmin = await _admin.saleIds();
    final itemsBySale = <String, List<CustomerRecordItem>>{};
    for (final row in await itemsQuery.get()) {
      final item = row.readTable(_db.saleItemTable);
      itemsBySale
          .putIfAbsent(item.saleId, () => [])
          .add(
            CustomerRecordItem(
              productName: row.readTable(_db.productTable).name,
              quantity: item.quantity,
            ),
          );
    }
    return [
      for (final sale in sales)
        CustomerRecord(
          id: sale.saleId,
          type: CustomerRecordType.sale,
          date: sale.saleDate,
          amount: sale.totalAmount,
          isCancelled: sale.status == RecordStatus.cancelled,
          cancelledByAdmin: byAdmin.contains(sale.saleId),
          visitId: sale.visitId,
          saleMethod: PaymentMethod.values.firstWhere(
            (m) => m.name == sale.paymentMethod,
            orElse: () => PaymentMethod.cash,
          ),
          saleItems: itemsBySale[sale.saleId] ?? const [],
        ),
    ];
  }

  Future<List<CustomerRecord>> _customerPayments(
    String customerId,
    int? limit,
  ) async {
    final paymentsQuery = _db.select(_db.paymentTable)
      ..where((t) => t.customerId.equals(customerId));
    if (limit != null) {
      paymentsQuery
        ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
        ..limit(limit);
    }
    final payments = await paymentsQuery.get();
    final byAdmin = await _admin.paymentIds();
    return [
      for (final payment in payments)
        CustomerRecord(
          id: payment.paymentId,
          type: CustomerRecordType.payment,
          date: payment.createdAt,
          amount: payment.amount,
          isCancelled: payment.status == RecordStatus.cancelled,
          cancelledByAdmin: byAdmin.contains(payment.paymentId),
          visitId: payment.visitId,
          saleId: payment.saleId,
          paymentType: PaymentType.fromDb(payment.paymentMethod),
          transferDate: payment.transferDate,
          operationId: payment.operationId,
          observations: _nonBlank(payment.notes),
        ),
    ];
  }

  /// Its units come from the units in favor: no amount and no method (S1).
  Future<List<CustomerRecord>> _customerRentalDeliveries(
    String customerId,
    int? limit,
  ) async {
    final query = _db.select(_db.rentalDeliveryTable)
      ..where((t) => t.customerId.equals(customerId));
    if (limit != null) {
      query
        ..orderBy([(t) => OrderingTerm.desc(t.deliveryDate)])
        ..limit(limit);
    }
    final deliveries = await query.get();
    final linesQuery =
        _db.select(_db.rentalDeliveryLineTable).join([
          innerJoin(
            _db.productTable,
            _db.productTable.productId.equalsExp(
              _db.rentalDeliveryLineTable.productId,
            ),
          ),
        ])..where(
          _db.rentalDeliveryLineTable.rentalDeliveryId.isIn(
            deliveries.map((d) => d.rentalDeliveryId),
          ),
        );
    final rejectedQuery = _db.selectOnly(_db.pendingChangeTable)
      ..addColumns([_db.pendingChangeTable.entityId])
      ..where(
        _db.pendingChangeTable.entity.equals(
              PendingEntity.rentalDelivery.wireName,
            ) &
            _db.pendingChangeTable.entityId.isIn(
              deliveries.map((d) => d.rentalDeliveryId),
            ) &
            DriftPendingChangeRepository.isRejection(_db.pendingChangeTable),
      );
    final rejected = {
      for (final row in await rejectedQuery.get())
        row.read(_db.pendingChangeTable.entityId)!,
    };
    final itemsByDelivery = <String, List<CustomerRecordItem>>{};
    for (final row in await linesQuery.get()) {
      final line = row.readTable(_db.rentalDeliveryLineTable);
      itemsByDelivery
          .putIfAbsent(line.rentalDeliveryId, () => [])
          .add(
            CustomerRecordItem(
              productName: row.readTable(_db.productTable).name,
              quantity: line.quantity,
            ),
          );
    }
    return [
      for (final delivery in deliveries)
        CustomerRecord(
          id: delivery.rentalDeliveryId,
          type: CustomerRecordType.rentalDelivery,
          date: delivery.deliveryDate,
          isCancelled: delivery.cancelledAt != null,
          isRejected: rejected.contains(delivery.rentalDeliveryId),
          visitId: delivery.visitId,
          saleItems: itemsByDelivery[delivery.rentalDeliveryId] ?? const [],
        ),
    ];
  }

  Future<List<CustomerRecord>> _customerCorrections(
    String customerId,
    int? limit,
  ) async {
    final query = _db.select(_db.balanceCorrectionTable).join([
      leftOuterJoin(
        _db.productTable,
        _db.productTable.productId.equalsExp(
          _db.balanceCorrectionTable.productId,
        ),
      ),
    ])..where(_db.balanceCorrectionTable.customerId.equals(customerId));
    if (limit != null) {
      query
        ..orderBy([OrderingTerm.desc(_db.balanceCorrectionTable.correctedAt)])
        ..limit(limit);
    }
    return query.map((row) {
      final correction = row.readTable(_db.balanceCorrectionTable);
      return CustomerRecord(
        id: correction.correctionId,
        type: CustomerRecordType.balanceCorrection,
        date: correction.correctedAt,
        visitId: correction.visitId,
        correctionTarget: BalanceTarget.values
            .where((t) => t.wireName == correction.target)
            .firstOrNull,
        containerType: correction.containerType,
        productName:
            row.readTableOrNull(_db.productTable)?.name ?? correction.productId,
        seenBalance: correction.seenBalance,
        countedBalance: correction.counted,
        observations: _nonBlank(correction.reason),
      );
    }).get();
  }

  /// Whole periods of a rental the customer paid ahead (field-test-8 S3),
  /// cancelled ones too, with the visit they were recorded on.
  Future<List<CustomerRecord>> _customerRentalPrepayments(
    String customerId,
    int? limit,
  ) async {
    final query = _db.select(_db.rentalPrepaymentTable)
      ..where((t) => t.customerId.equals(customerId));
    if (limit != null) {
      query
        ..orderBy([(t) => OrderingTerm.desc(t.recordedAt)])
        ..limit(limit);
    }
    final rows = await query.get();
    return rows.map((row) {
      final prepayment = DriftRentalPrepaymentRepository.fromRow(
        row,
        unsent: const {},
      );
      return CustomerRecord(
        id: prepayment.id,
        type: CustomerRecordType.rentalPrepayment,
        date: prepayment.recordedAt,
        amount: prepayment.amount,
        isCancelled: prepayment.status == RentalPrepaymentStatus.cancelled,
        visitId: prepayment.visitId,
        transferDate: prepayment.transferDate,
        rentalPrepayment: prepayment,
      );
    }).toList();
  }

  /// A reversal only undoes another movement, so it is not listed; the
  /// movement of a cancelled sale or rental delivery is listed as cancelled
  /// instead.
  Future<List<CustomerRecord>> _customerMovements(
    String customerId,
    int? limit,
  ) async {
    final query =
        _db.select(_db.containerMovementTable).join([
          leftOuterJoin(
            _db.saleTable,
            _db.saleTable.saleId.equalsExp(_db.containerMovementTable.saleId),
          ),
          leftOuterJoin(
            _db.rentalDeliveryTable,
            _db.rentalDeliveryTable.rentalDeliveryId.equalsExp(
              _db.containerMovementTable.rentalDeliveryId,
            ),
          ),
        ])..where(
          _db.containerMovementTable.customerId.equals(customerId) &
              _db.containerMovementTable.reversesMovementId.isNull(),
        );
    if (limit != null) {
      query
        ..orderBy([OrderingTerm.desc(_db.containerMovementTable.createdAt)])
        ..limit(limit);
    }
    return query.map((row) {
      final movement = row.readTable(_db.containerMovementTable);
      return CustomerRecord(
        id: movement.containerMovementId,
        type: CustomerRecordType.containerMovement,
        date: movement.createdAt,
        isCancelled:
            row.readTableOrNull(_db.saleTable)?.status ==
                RecordStatus.cancelled ||
            row.readTableOrNull(_db.rentalDeliveryTable)?.cancelledAt != null,
        // The visit or sale it was made with, to group it with that visit.
        visitId: movement.visitId,
        saleId: movement.saleId,
        containerType: movement.containerType,
        deliveredQuantity: movement.deliveredQuantity,
        returnedQuantity: movement.returnedQuantity,
      );
    }).get();
  }

  Future<List<HistoryEntry>> _toEntries(
    List<PendingChangeTableData> rows,
  ) async {
    final idsByEntity = <PendingEntity, Set<String>>{};
    for (final row in rows) {
      idsByEntity
          .putIfAbsent(PendingEntity.fromWire(row.entity), () => {})
          .add(row.entityId);
    }
    final details = await _loadDetails(idsByEntity);
    // Closing a visit also queues a stop update; the visit row already says
    // what happened at that stop.
    final visitedStops = {
      for (final id in idsByEntity[PendingEntity.visit] ?? const <String>{})
        ?details[_key(PendingEntity.visit, id)]?.routeStopId,
    };
    // A rejected create rolled back on the device has no local row left; its
    // queue entry still carries the customer it belonged to.
    final payloads = {
      for (final row in rows)
        row.pendingChangeId: row.payload == null
            ? null
            : jsonDecode(row.payload!) as Map<String, dynamic>,
    };
    String? payloadCustomer(int id) => switch (payloads[id]?['customerId']) {
      final String customerId => customerId,
      _ => null,
    };
    final names = await _customerNames({
      ...details.values.map((d) => d.customerId).whereType<String>(),
      ...?idsByEntity[PendingEntity.customer],
      ...rows
          .map((r) => payloadCustomer(r.pendingChangeId))
          .whereType<String>(),
    });

    final shown = rows.where(
      (row) =>
          !(row.entity == PendingEntity.routeStop.wireName &&
              row.action == PendingAction.update.wireName &&
              visitedStops.contains(row.entityId)),
    );
    return shown.map((row) {
      final entity = PendingEntity.fromWire(row.entity);
      final action = PendingAction.fromWire(row.action);
      final payload = payloads[row.pendingChangeId];
      final refused = payload?[PendingChange.rejectedValuesKey];
      final fields = payload?[PendingChange.changedFieldsKey];
      final detail = entity == PendingEntity.customer
          ? _Detail(customerId: row.entityId)
          : details[_key(entity, row.entityId)] ?? const _Detail();
      final customerId =
          detail.customerId ?? payloadCustomer(row.pendingChangeId);
      return HistoryEntry(
        id: row.pendingChangeId,
        type: _typeOf(entity),
        customerId: customerId,
        // A reorder belongs to the route, not to a customer.
        customerName: switch (entity) {
          PendingEntity.routeStopOrder => _dayRoute,
          // A folder order belongs to the weekday folder (FT7 S5).
          PendingEntity.folderOrder => _folders,
          // An expense belongs to the driver's day, not to a customer.
          PendingEntity.driverExpense ||
          PendingEntity.driverExpenseCancellation => _dayExpenses,
          _ => names[customerId] ?? _unknownCustomer,
        },
        date: row.createdAt,
        amount: detail.amount,
        description: switch (entity) {
          // The record's own detail describes the record, not its
          // cancellation.
          PendingEntity.saleCancellation ||
          PendingEntity.paymentCancellation ||
          PendingEntity.driverExpenseCancellation ||
          PendingEntity.rentalPrepaymentCancellation => _describe(
            entity,
            action,
          ),
          PendingEntity.driverExpense =>
            detail.description == null
                ? _describe(entity, action)
                : '${_describe(entity, action)} · ${detail.description}',
          PendingEntity.customerAddress || PendingEntity.customerPreference =>
            _describeToggle(entity, action, row),
          // The stop's shape names only its creation.
          PendingEntity.routeStop when action != PendingAction.insert =>
            _describe(entity, action),
          _ => detail.description ?? _describe(entity, action),
        },
        status: PendingStatus.fromWire(row.status),
        rejectionReason: row.rejectionReason,
        rejectedValues: refused is Map<String, dynamic> ? refused : null,
        rollback: RejectionRollback.fromWire(
          payload?[PendingChange.rollbackKey],
        ),
        changedFields: fields is List ? fields.cast<String>() : null,
      );
    }).toList();
  }

  Future<Map<String, _Detail>> _loadDetails(
    Map<PendingEntity, Set<String>> idsByEntity,
  ) async {
    final details = <String, _Detail>{};
    for (final MapEntry(key: entity, value: ids) in idsByEntity.entries) {
      final found = switch (entity) {
        PendingEntity.customer => const <String, _Detail>{},
        PendingEntity.routeStop => await _routeStops(ids),
        PendingEntity.visit => await _visits(ids),
        PendingEntity.containerMovement => await _containerMovements(ids),
        PendingEntity.sale ||
        PendingEntity.saleCancellation => await _sales(ids),
        PendingEntity.payment ||
        PendingEntity.paymentCancellation => await _payments(ids),
        PendingEntity.customerAgreement => await _agreements(ids),
        PendingEntity.customerAddress => await _addresses(ids),
        PendingEntity.customerPreference => await _preferences(ids),
        PendingEntity.balanceCorrection => await _balanceCorrections(ids),
        PendingEntity.routeStopOrder ||
        PendingEntity.folderOrder => const <String, _Detail>{},
        PendingEntity.customerRentalEnding ||
        PendingEntity.customerRentalStart ||
        PendingEntity.customerRentalSchedule => await _rentals(ids),
        PendingEntity.scheduledVisit => await _scheduledVisits(ids),
        PendingEntity.rentalDelivery ||
        PendingEntity.rentalDeliveryCancellation => await _rentalDeliveries(
          ids,
        ),
        PendingEntity.customerRentalQuantityChange =>
          await _rentalQuantityChanges(ids),
        PendingEntity.driverExpense ||
        PendingEntity.driverExpenseCancellation => await _driverExpenses(ids),
        PendingEntity.rentalPrepayment ||
        PendingEntity.rentalPrepaymentCancellation => await _rentalPrepayments(
          ids,
        ),
      };
      for (final MapEntry(:key, :value) in found.entries) {
        details[_key(entity, key)] = value;
      }
    }
    return details;
  }

  Future<Map<String, _Detail>> _driverExpenses(Set<String> ids) async {
    final rows = await (_db.select(
      _db.driverExpenseTable,
    )..where((t) => t.expenseId.isIn(ids))).get();
    return {
      for (final r in rows)
        r.expenseId: _Detail(
          amount: r.amount,
          description: ExpenseCategory.fromWire(r.category).label,
        ),
    };
  }

  Future<Map<String, _Detail>> _rentalPrepayments(Set<String> ids) async {
    final rows = await (_db.select(
      _db.rentalPrepaymentTable,
    )..where((t) => t.prepaymentId.isIn(ids))).get();
    // Its periods and method (field-test-8 S3); its cancellation's row
    // names only the cancellation.
    return {
      for (final r in rows)
        r.prepaymentId: _Detail(
          customerId: r.customerId,
          amount: r.amount,
          description: _describePrepayment(
            DriftRentalPrepaymentRepository.fromRow(r, unsent: const {}),
          ),
        ),
    };
  }

  Future<Map<String, _Detail>> _rentalQuantityChanges(Set<String> ids) async {
    final rows = await (_db.select(
      _db.customerRentalQuantityChangeTable,
    )..where((t) => t.changeId.isIn(ids))).get();
    return {
      for (final r in rows) r.changeId: _Detail(customerId: r.customerId),
    };
  }

  Future<Map<String, _Detail>> _rentals(Set<String> ids) async {
    final rows = await (_db.select(
      _db.customerRentalTable,
    )..where((t) => t.rentalId.isIn(ids))).get();
    return {
      for (final r in rows) r.rentalId: _Detail(customerId: r.customerId),
    };
  }

  Future<Map<String, _Detail>> _rentalDeliveries(Set<String> ids) async {
    final rows = await (_db.select(
      _db.rentalDeliveryTable,
    )..where((t) => t.rentalDeliveryId.isIn(ids))).get();
    return {
      for (final r in rows)
        r.rentalDeliveryId: _Detail(customerId: r.customerId),
    };
  }

  Future<Map<String, _Detail>> _scheduledVisits(Set<String> ids) async {
    final rows = await (_db.select(_db.scheduledVisitTable).join([
      innerJoin(
        _db.routeStopTable,
        _db.routeStopTable.routeStopId.equalsExp(
          _db.scheduledVisitTable.rescheduledFromStopId,
        ),
      ),
    ])..where(_db.scheduledVisitTable.scheduledVisitId.isIn(ids))).get();
    return {
      for (final r in rows)
        r.readTable(_db.scheduledVisitTable).scheduledVisitId: _Detail(
          customerId: r.readTable(_db.routeStopTable).customerId,
        ),
    };
  }

  Future<Map<String, _Detail>> _routeStops(Set<String> ids) async {
    final rows = await (_db.select(
      _db.routeStopTable,
    )..where((t) => t.routeStopId.isIn(ids))).get();
    return {
      for (final r in rows)
        r.routeStopId: _Detail(
          customerId: r.customerId,
          // An app-created stop either reschedules a same-day stop or puts
          // a customer created on the street on today's route (S7, L10).
          description: r.rescheduledFromStopId == null
              ? _newCustomerStop
              : null,
        ),
    };
  }

  static const _newCustomerStop = 'Parada de cliente nuevo';

  Future<Map<String, _Detail>> _visits(Set<String> ids) async {
    final query = _db.select(_db.visitTable).join([
      leftOuterJoin(
        _db.visitOutcomeTable,
        _db.visitOutcomeTable.id.equalsExp(_db.visitTable.outcomeId),
      ),
    ])..where(_db.visitTable.visitId.isIn(ids));
    final details = <String, _Detail>{};
    for (final row in await query.get()) {
      final visit = row.readTable(_db.visitTable);
      details[visit.visitId] = _Detail(
        customerId: visit.customerId,
        routeStopId: visit.routeStopId,
        description: _joinNonBlank([
          row.readTableOrNull(_db.visitOutcomeTable)?.name,
          visit.observations,
        ]),
      );
    }
    return details;
  }

  Future<Map<String, _Detail>> _containerMovements(Set<String> ids) async {
    final rows = await (_db.select(
      _db.containerMovementTable,
    )..where((t) => t.containerMovementId.isIn(ids))).get();
    return {
      for (final r in rows)
        r.containerMovementId: _Detail(
          customerId: r.customerId,
          description:
              'Entregó ${r.deliveredQuantity} · Devolvió ${r.returnedQuantity}',
        ),
    };
  }

  Future<Map<String, _Detail>> _balanceCorrections(Set<String> ids) async {
    final rows = await (_db.select(
      _db.balanceCorrectionTable,
    )..where((t) => t.correctionId.isIn(ids))).get();
    final productIds = {for (final r in rows) ?r.productId};
    final productNames = {
      for (final p in await (_db.select(
        _db.productTable,
      )..where((t) => t.productId.isIn(productIds))).get())
        p.productId: p.name,
    };
    String describe(BalanceCorrectionTableData r) => switch (r) {
      BalanceCorrectionTableData(productId: final productId?) =>
        'Bidones a favor ${productNames[productId] ?? productId}: '
            '${r.seenBalance} → ${r.counted} · ${r.reason}',
      BalanceCorrectionTableData(containerType: final type?) =>
        'Envases $type: ${r.seenBalance.round()} → '
            '${r.counted.round()} · ${r.reason}',
      _ =>
        '${formatAccountBalance(r.seenBalance)} → '
            '${formatAccountBalance(r.counted)} · ${r.reason}',
    };
    return {
      for (final r in rows)
        r.correctionId: _Detail(
          customerId: r.customerId,
          description: describe(r),
        ),
    };
  }

  Future<Map<String, _Detail>> _sales(Set<String> ids) async {
    final rows = await (_db.select(
      _db.saleTable,
    )..where((t) => t.saleId.isIn(ids))).get();
    return {
      for (final r in rows)
        r.saleId: _Detail(
          customerId: r.customerId,
          amount: r.totalAmount,
          description: r.paymentMethod == PaymentMethod.credit.name
              ? 'Venta fiada'
              : null,
        ),
    };
  }

  Future<Map<String, _Detail>> _payments(Set<String> ids) async {
    final rows = await (_db.select(
      _db.paymentTable,
    )..where((t) => t.paymentId.isIn(ids))).get();
    return {
      for (final r in rows)
        r.paymentId: _Detail(
          customerId: r.customerId,
          amount: r.amount,
          // A transfer made on another day says so (S1, #15).
          description: _joinNonBlank([
            r.notes,
            TransferDate.transferredOnLabel(
              r.transferDate,
              registeredAt: r.createdAt,
            ),
          ]),
        ),
    };
  }

  Future<Map<String, _Detail>> _agreements(Set<String> ids) async {
    final rows = await (_db.select(
      _db.customerAgreementTable,
    )..where((t) => t.agreementId.isIn(ids))).get();
    return {
      for (final r in rows)
        r.agreementId: _Detail(customerId: r.customerId, amount: r.unitPrice),
    };
  }

  Future<Map<String, _Detail>> _addresses(Set<String> ids) async {
    final rows = await (_db.select(
      _db.customerAddressTable,
    )..where((t) => t.addressId.isIn(ids))).get();
    return {
      for (final r in rows) r.addressId: _Detail(customerId: r.customerId),
    };
  }

  Future<Map<String, _Detail>> _preferences(Set<String> ids) async {
    final rows = await (_db.select(
      _db.customerPreferenceTable,
    )..where((t) => t.customerPreferenceId.isIn(ids))).get();
    return {
      for (final r in rows)
        r.customerPreferenceId: _Detail(customerId: r.customerId),
    };
  }

  /// A disable is an update whose payload turns the address or preference
  /// off.
  static String _describeToggle(
    PendingEntity entity,
    PendingAction action,
    PendingChangeTableData row,
  ) {
    final payload = row.payload == null ? null : jsonDecode(row.payload!);
    if (payload is Map && payload['enabled'] == false) {
      return entity == PendingEntity.customerPreference
          ? 'Preferencia desactivada'
          : 'Dirección desactivada';
    }
    return _describe(entity, action);
  }

  Future<Map<String, String>> _customerNames(Set<String> ids) async {
    if (ids.isEmpty) return const {};
    final rows = await (_db.select(
      _db.customerTable,
    )..where((t) => t.customerId.isIn(ids))).get();
    return {for (final r in rows) r.customerId: r.name};
  }

  /// E.g. "Cuotas de alquiler adelantadas · 2 cuotas · Efectivo".
  static String _describePrepayment(RentalPrepayment prepayment) => [
    _describe(PendingEntity.rentalPrepayment, PendingAction.insert),
    rentalPrepaymentPeriodsText(prepayment.periods),
    rentalPrepaymentMethodText(prepayment),
  ].join(' · ');

  static String _key(PendingEntity entity, String id) =>
      '${entity.wireName}:$id';

  static String? _nonBlank(String? value) =>
      value == null || value.trim().isEmpty ? null : value;

  static String? _joinNonBlank(List<String?> values) {
    final parts = values.map(_nonBlank).whereType<String>();
    return parts.isEmpty ? null : parts.join(' · ');
  }

  static HistoryEntryType _typeOf(PendingEntity entity) => switch (entity) {
    PendingEntity.customer => HistoryEntryType.customer,
    PendingEntity.routeStop ||
    PendingEntity.routeStopOrder ||
    PendingEntity.folderOrder ||
    PendingEntity.scheduledVisit => HistoryEntryType.routeStop,
    PendingEntity.visit => HistoryEntryType.visit,
    PendingEntity.containerMovement ||
    PendingEntity.rentalDelivery ||
    PendingEntity.rentalDeliveryCancellation => HistoryEntryType.delivery,
    PendingEntity.sale ||
    PendingEntity.saleCancellation => HistoryEntryType.sale,
    PendingEntity.payment ||
    PendingEntity.paymentCancellation => HistoryEntryType.payment,
    PendingEntity.customerAgreement => HistoryEntryType.agreement,
    PendingEntity.customerAddress ||
    PendingEntity.customerPreference ||
    PendingEntity.balanceCorrection ||
    PendingEntity.customerRentalEnding ||
    PendingEntity.customerRentalStart ||
    PendingEntity.customerRentalSchedule ||
    PendingEntity.customerRentalQuantityChange => HistoryEntryType.customer,
    PendingEntity.driverExpense ||
    PendingEntity.driverExpenseCancellation => HistoryEntryType.expense,
    // Money the customer paid ahead for the rental (S6, #7).
    PendingEntity.rentalPrepayment ||
    PendingEntity.rentalPrepaymentCancellation => HistoryEntryType.payment,
  };

  static String _describe(
    PendingEntity entity,
    PendingAction action,
  ) => switch ((entity, action)) {
    (PendingEntity.customer, PendingAction.insert) => 'Cliente nuevo',
    (PendingEntity.customer, PendingAction.update) => 'Cliente editado',
    (PendingEntity.customer, PendingAction.delete) => 'Cliente eliminado',
    (PendingEntity.routeStop, PendingAction.insert) => 'Parada reprogramada',
    (PendingEntity.routeStop, _) => 'Parada actualizada',
    (PendingEntity.visit, _) => 'Visita registrada',
    (PendingEntity.containerMovement, _) => 'Movimiento de envases',
    (PendingEntity.sale, _) => 'Venta registrada',
    (PendingEntity.payment, _) => 'Cobro registrado',
    (PendingEntity.customerAgreement, _) => 'Acuerdo de precio creado',
    (PendingEntity.saleCancellation, _) => 'Venta anulada',
    (PendingEntity.paymentCancellation, _) => 'Cobro anulado',
    (PendingEntity.customerAddress, PendingAction.insert) =>
      'Dirección agregada',
    (PendingEntity.customerAddress, _) => 'Dirección actualizada',
    (PendingEntity.customerPreference, PendingAction.insert) =>
      'Preferencia agregada',
    (PendingEntity.customerPreference, _) => 'Preferencia actualizada',
    (PendingEntity.balanceCorrection, _) => 'Saldo corregido',
    (PendingEntity.routeStopOrder, _) => 'Orden de paradas cambiado',
    (PendingEntity.folderOrder, _) => 'Orden de carpeta cambiado',
    (PendingEntity.customerRentalEnding, _) => 'Alquiler dado de baja',
    (PendingEntity.customerRentalStart, _) => 'Alquiler dado de alta',
    (PendingEntity.customerRentalSchedule, _) => 'Día de cobro cargado',
    (PendingEntity.scheduledVisit, _) => 'Visita reprogramada a otro día',
    (PendingEntity.rentalDelivery, _) => 'Entrega de alquiler',
    (PendingEntity.rentalDeliveryCancellation, _) =>
      'Entrega de alquiler anulada',
    (PendingEntity.customerRentalQuantityChange, _) =>
      'Cantidad del alquiler cambiada',
    (PendingEntity.driverExpense, PendingAction.insert) => 'Gasto registrado',
    (PendingEntity.driverExpense, _) => 'Gasto editado',
    (PendingEntity.driverExpenseCancellation, _) => 'Gasto anulado',
    (PendingEntity.rentalPrepayment, _) => 'Cuotas de alquiler adelantadas',
    (PendingEntity.rentalPrepaymentCancellation, _) =>
      'Adelanto de alquiler anulado',
  };
}

class _Detail {
  const _Detail({
    this.customerId,
    this.routeStopId,
    this.amount,
    this.description,
  });

  final String? customerId;

  /// Stop a visit was made at; only set for visits.
  final String? routeStopId;
  final int? amount;
  final String? description;
}
