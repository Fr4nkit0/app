import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/balance_corrections/domain/models/balance_correction.dart';
import 'package:app/features/history/data/remote/customer_history_remote.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/domain/transfer_date.dart';
import 'package:app/features/sales/data/database/record_status.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/push/container_movement_pusher.dart';
import 'package:app/features/sync/push/customer_rental_ending_pusher.dart';

/// Reads a customer's downloaded server history (S3) as [CustomerRecord]s,
/// leaving out every record the device also stores: the device's copy wins.
class DownloadedCustomerRecords {
  DownloadedCustomerRecords(this._db);

  final AppDatabase _db;

  /// The id a downloaded record is listed with.
  static String recordId(DownloadedRecordKind kind, int serverId) =>
      'server:${kind.wireName}:$serverId';

  /// The newest [limit] downloaded records of [customerId] the device does
  /// not store itself (every one when [limit] is null), newest first.
  Future<List<CustomerRecord>> newest(String customerId, int? limit) async {
    final local = await _LocalCopies.load(_db, customerId);
    final t = _db.customerHistoryRecordTable;
    final query = _db.select(t)
      ..where(
        (t) =>
            t.customerId.equals(customerId) &
            t.listed.equals(true) &
            local.excludes(t),
      )
      ..orderBy([
        (t) => OrderingTerm.desc(t.occurredAt),
        (t) => OrderingTerm.desc(t.serverId),
      ]);
    if (limit != null) query.limit(limit);
    final rows = await query.get();
    if (rows.isEmpty) return const [];
    return _Mapper(_db, customerId, local, rows).map();
  }
}

/// The ids of the records of a customer the device stores, by kind: their
/// server ids and the client uuids they were sent with.
class _LocalCopies {
  _LocalCopies();

  final serverIds = <DownloadedRecordKind, Set<int>>{};
  final uuids = <DownloadedRecordKind, Set<String>>{};

  /// The route stop of each local visit, by its server id and by its id.
  final stopOfVisitServerId = <int, String>{};
  final stopOfVisitId = <String, String>{};

  /// The local sales, by server id, and the cancelled ones' ids.
  final saleOfServerId = <int, String>{};
  final localSaleIds = <String>{};
  final cancelledSaleIds = <String>{};

  void _add(DownloadedRecordKind kind, int? serverId, Iterable<String> ids) {
    if (serverId != null) serverIds.putIfAbsent(kind, () => {}).add(serverId);
    uuids.putIfAbsent(kind, () => {}).addAll(ids);
  }

  static Future<_LocalCopies> load(AppDatabase db, String customerId) async {
    final local = _LocalCopies();
    for (final v in await (db.select(
      db.visitTable,
    )..where((t) => t.customerId.equals(customerId))).get()) {
      local._add(DownloadedRecordKind.visit, v.serverId, [v.visitId]);
      if (v.serverId != null) {
        local.stopOfVisitServerId[v.serverId!] = v.routeStopId;
      }
      local.stopOfVisitId[v.visitId] = v.routeStopId;
    }
    for (final s in await (db.select(
      db.saleTable,
    )..where((t) => t.customerId.equals(customerId))).get()) {
      local._add(DownloadedRecordKind.sale, s.serverId, [s.saleId]);
      if (s.serverId != null) local.saleOfServerId[s.serverId!] = s.saleId;
      local.localSaleIds.add(s.saleId);
      if (s.status == RecordStatus.cancelled) {
        local.cancelledSaleIds.add(s.saleId);
      }
    }
    for (final p in await (db.select(
      db.paymentTable,
    )..where((t) => t.customerId.equals(customerId))).get()) {
      local._add(DownloadedRecordKind.payment, p.serverId, [p.paymentId]);
    }
    for (final d in await (db.select(
      db.rentalDeliveryTable,
    )..where((t) => t.customerId.equals(customerId))).get()) {
      local._add(DownloadedRecordKind.rentalDelivery, d.serverId, [
        d.rentalDeliveryId,
      ]);
    }
    for (final c in await (db.select(
      db.balanceCorrectionTable,
    )..where((t) => t.customerId.equals(customerId))).get()) {
      local._add(DownloadedRecordKind.balanceCorrection, c.serverId, [
        c.correctionId,
      ]);
    }
    // A movement travels under its own id, its return half under one
    // derived from it, a rental start's or quantity change's under that
    // record's id and an ending's under one derived from its queued change.
    for (final m in await (db.select(
      db.containerMovementTable,
    )..where((t) => t.customerId.equals(customerId))).get()) {
      local._add(DownloadedRecordKind.containerMovement, m.serverId, [
        m.containerMovementId,
        ContainerMovementPusher.returnUuid(m.containerMovementId),
        ?m.rentalStartId,
        ?m.rentalQuantityChangeId,
      ]);
    }
    final endings =
        await (db.select(db.pendingChangeTable)..where(
              (t) =>
                  t.entity.equals(PendingEntity.customerRentalEnding.wireName),
            ))
            .get();
    local._add(DownloadedRecordKind.containerMovement, null, [
      for (final e in endings) endingUuid(e.entityId, e.pendingChangeId),
    ]);
    return local;
  }

  /// The downloaded rows with no local copy.
  Expression<bool> excludes($CustomerHistoryRecordTableTable t) {
    Expression<bool> stored = const Constant(false);
    for (final kind in DownloadedRecordKind.values) {
      final ids = serverIds[kind] ?? const <int>{};
      final sent = uuids[kind] ?? const <String>{};
      if (ids.isEmpty && sent.isEmpty) continue;
      // A record sent without a client uuid matches by server id only (a
      // NULL in the test would drop the row).
      stored |=
          t.kind.equals(kind.wireName) &
          (t.serverId.isIn(ids) |
              (t.clientUuid.isNotNull() & t.clientUuid.isIn(sent)));
    }
    return stored.not();
  }
}

/// Turns the downloaded rows of one read into [CustomerRecord]s, resolving
/// the catalogs and the records they link to.
class _Mapper {
  _Mapper(this._db, this._customerId, this._local, this._rows);

  final AppDatabase _db;
  final String _customerId;
  final _LocalCopies _local;
  final List<CustomerHistoryRecordTableData> _rows;

  late final Map<int, String> _productNames;
  late final Map<int, VisitOutcomeTableData> _outcomes;
  late final Map<int, String> _containerCodes;
  late final Map<int, String> _methodCodes;

  /// The downloaded visits and sales the rows link to, by server id.
  late final Map<int, CustomerHistoryRecordTableData> _linkedVisits;
  late final Map<int, CustomerHistoryRecordTableData> _linkedSales;

  /// The payments of the downloaded sales the rows list, by sale.
  late final Map<int, List<HistoryJson>> _paymentsBySale;

  /// The downloaded movements a reversal undid.
  late final Set<int> _reversed;

  static HistoryJson _json(CustomerHistoryRecordTableData row) =>
      jsonDecode(row.payload) as HistoryJson;

  Future<List<CustomerRecord>> map() async {
    final payloads = [for (final r in _rows) _json(r)];
    final productIds = <int>{
      for (final p in payloads) ...[
        ?_int(p['product_id']),
        for (final d in (p['details'] as List?) ?? const [])
          ?_int((d as Map)['product_id']),
      ],
    };
    _productNames = {
      for (final p in await (_db.select(
        _db.productTable,
      )..where((t) => t.serverId.isIn(productIds))).get())
        p.serverId!: p.name,
    };
    _outcomes = {
      for (final o in await _db.select(_db.visitOutcomeTable).get()) o.id: o,
    };
    _containerCodes = {
      for (final c in await _db.select(_db.containerTypeTable).get())
        c.id: c.code,
    };
    _methodCodes = {
      for (final m in await _db.select(_db.paymentMethodTable).get())
        m.id: m.code,
    };
    _linkedVisits = await _downloaded(DownloadedRecordKind.visit, {
      for (final r in _rows) ?r.serverVisitId,
    });
    final saleIds = {
      for (final r in _rows) ...[
        ?r.serverSaleId,
        if (r.kind == DownloadedRecordKind.sale.wireName) r.serverId,
      ],
    };
    _linkedSales = await _downloaded(DownloadedRecordKind.sale, saleIds);
    _paymentsBySale = {};
    final t = _db.customerHistoryRecordTable;
    for (final payment
        in await (_db.select(t)..where(
              (t) =>
                  t.customerId.equals(_customerId) &
                  t.kind.equals(DownloadedRecordKind.payment.wireName) &
                  t.serverSaleId.isIn(saleIds),
            ))
            .get()) {
      _paymentsBySale
          .putIfAbsent(payment.serverSaleId!, () => [])
          .add(_json(payment));
    }
    final movementIds = {
      for (final r in _rows)
        if (r.kind == DownloadedRecordKind.containerMovement.wireName)
          r.serverId,
    };
    _reversed = {
      for (final r
          in await (_db.select(t)..where(
                (t) =>
                    t.customerId.equals(_customerId) &
                    t.kind.equals(
                      DownloadedRecordKind.containerMovement.wireName,
                    ) &
                    t.reversesServerId.isIn(movementIds),
              ))
              .get())
        r.reversesServerId!,
    };
    return [
      for (final (i, row) in _rows.indexed)
        _record(DownloadedRecordKind.fromWire(row.kind), row, payloads[i]),
    ];
  }

  Future<Map<int, CustomerHistoryRecordTableData>> _downloaded(
    DownloadedRecordKind kind,
    Set<int> serverIds,
  ) async {
    if (serverIds.isEmpty) return const {};
    final t = _db.customerHistoryRecordTable;
    return {
      for (final r
          in await (_db.select(t)..where(
                (t) =>
                    t.kind.equals(kind.wireName) & t.serverId.isIn(serverIds),
              ))
              .get())
        r.serverId: r,
    };
  }

  CustomerRecord _record(
    DownloadedRecordKind kind,
    CustomerHistoryRecordTableData row,
    HistoryJson j,
  ) {
    final id = DownloadedCustomerRecords.recordId(kind, row.serverId);
    final visitId = _visitOf(row.serverVisitId);
    return switch (kind) {
      DownloadedRecordKind.visit => CustomerRecord(
        id: id,
        type: CustomerRecordType.visit,
        date: row.occurredAt,
        isDownloaded: true,
        outcomeName: _outcomes[_int(j['outcome_id'])]?.name,
        outcomeCode: _outcomes[_int(j['outcome_id'])]?.code,
        outcomeTriggersReschedule:
            _outcomes[_int(j['outcome_id'])]?.triggersReschedule ?? false,
        observations: _nonBlank(j['notes']),
      ),
      DownloadedRecordKind.sale => CustomerRecord(
        id: id,
        type: CustomerRecordType.sale,
        date: row.occurredAt,
        isDownloaded: true,
        amount: _pesos(j['total']),
        isCancelled: _cancelled(j),
        visitId: visitId,
        saleMethod: _saleMethod(row.serverId, j),
        saleItems: _items(j),
      ),
      DownloadedRecordKind.payment => CustomerRecord(
        id: id,
        type: CustomerRecordType.payment,
        date: row.occurredAt,
        isDownloaded: true,
        amount: _pesos(j['amount']),
        isCancelled: _cancelled(j),
        visitId: visitId,
        saleId: _saleOf(row.serverSaleId),
        paymentType: _paymentType(j),
        transferDate: _paymentType(j) == PaymentType.transfer
            ? TransferDate.fromWire(j['transfer_date'])
            : null,
        observations: _nonBlank(j['notes']),
      ),
      DownloadedRecordKind.containerMovement => CustomerRecord(
        id: id,
        type: CustomerRecordType.containerMovement,
        date: row.occurredAt,
        isDownloaded: true,
        isCancelled:
            _reversed.contains(row.serverId) ||
            _saleCancelled(row.serverSaleId),
        visitId: visitId,
        saleId: _saleOf(row.serverSaleId),
        containerType: _containerCodes[_int(j['container_type_id'])],
        deliveredQuantity: j['movement_type'] == 'DELIVERED'
            ? _count(j['quantity'])
            : 0,
        returnedQuantity: j['movement_type'] == 'RETURNED'
            ? _count(j['quantity'])
            : 0,
      ),
      DownloadedRecordKind.rentalDelivery => CustomerRecord(
        id: id,
        type: CustomerRecordType.rentalDelivery,
        date: row.occurredAt,
        isDownloaded: true,
        isCancelled: j['cancelled_at'] != null,
        visitId: visitId,
        saleItems: _items(j),
      ),
      DownloadedRecordKind.balanceCorrection => _correction(id, row, j),
    };
  }

  CustomerRecord _correction(
    String id,
    CustomerHistoryRecordTableData row,
    HistoryJson j,
  ) {
    final target = BalanceTarget.values
        .where((t) => t.wireName == j['target'])
        .firstOrNull;
    return CustomerRecord(
      id: id,
      type: CustomerRecordType.balanceCorrection,
      date: row.occurredAt,
      isDownloaded: true,
      visitId: _visitOf(row.serverVisitId),
      correctionTarget: target,
      containerType: _containerCodes[_int(j['container_type_id'])],
      productName: _productName(_int(j['product_id'])),
      seenBalance: _nullablePesos(j['seen_balance']),
      countedBalance: _nullablePesos(j['counted']),
      observations: _nonBlank(j['reason']),
    );
  }

  /// The local visit's stop when the device stores it, as its own records
  /// link to it; the downloaded visit otherwise.
  String? _visitOf(int? serverVisitId) {
    if (serverVisitId == null) return null;
    final stop =
        _local.stopOfVisitServerId[serverVisitId] ??
        _local.stopOfVisitId[_linkedVisits[serverVisitId]?.clientUuid];
    return stop ??
        DownloadedCustomerRecords.recordId(
          DownloadedRecordKind.visit,
          serverVisitId,
        );
  }

  /// The local sale when the device stores it; the downloaded one
  /// otherwise.
  String? _saleOf(int? serverSaleId) {
    if (serverSaleId == null) return null;
    final uuid = _linkedSales[serverSaleId]?.clientUuid;
    return _local.saleOfServerId[serverSaleId] ??
        (_local.localSaleIds.contains(uuid) ? uuid : null) ??
        DownloadedCustomerRecords.recordId(
          DownloadedRecordKind.sale,
          serverSaleId,
        );
  }

  bool _saleCancelled(int? serverSaleId) {
    if (serverSaleId == null) return false;
    final local = _saleOf(serverSaleId);
    if (_local.cancelledSaleIds.contains(local)) return true;
    final downloaded = _linkedSales[serverSaleId];
    return downloaded != null && _cancelled(_json(downloaded));
  }

  /// A credit sale is fiado; any other by what its downloaded payments
  /// paid it with, cash when none was downloaded.
  PaymentMethod _saleMethod(int serverSaleId, HistoryJson sale) {
    if (sale['is_credit_sale'] == true) return PaymentMethod.credit;
    final cancelled = _cancelled(sale);
    final types = {
      for (final p in _paymentsBySale[serverSaleId] ?? const <HistoryJson>[])
        if (cancelled || !_cancelled(p)) _paymentType(p),
    };
    final cash = types.contains(PaymentType.cash);
    final transfer = types.contains(PaymentType.transfer);
    return cash && transfer
        ? PaymentMethod.mixed
        : transfer
        ? PaymentMethod.transfer
        : PaymentMethod.cash;
  }

  PaymentType _paymentType(HistoryJson payment) =>
      switch (_methodCodes[_int(payment['payment_method_id'])]) {
        'TRANSFER' => PaymentType.transfer,
        'CREDIT' => PaymentType.credit,
        _ => PaymentType.cash,
      };

  List<CustomerRecordItem> _items(HistoryJson record) => [
    for (final d in (record['details'] as List?) ?? const [])
      CustomerRecordItem(
        productName: _productName(_int((d as Map)['product_id'])) ?? 'Producto',
        quantity: _count(d['quantity']),
      ),
  ];

  /// A product missing from the catalog is still named.
  String? _productName(int? serverId) => serverId == null
      ? null
      : _productNames[serverId] ?? 'Producto #$serverId';

  /// The server writes the status in either case; a cancellation date
  /// says it too.
  static bool _cancelled(HistoryJson record) =>
      (record['status'] as String?)?.toLowerCase() ==
          RecordStatus.cancelled.toLowerCase() ||
      record['cancelled_at'] != null;

  static int? _int(Object? v) => switch (v) {
    final int i => i,
    final num n => n.toInt(),
    final String s => int.tryParse(s),
    _ => null,
  };

  static double? _number(Object? v) => switch (v) {
    final num n => n.toDouble(),
    final String s => double.tryParse(s),
    _ => null,
  };

  /// Money (a number or a decimal string such as "1500.00") in whole
  /// pesos.
  static int _pesos(Object? v) => (_number(v) ?? 0).round();
  static int? _nullablePesos(Object? v) => _number(v)?.round();
  static int _count(Object? v) => (_number(v) ?? 0).round();

  static String? _nonBlank(Object? v) =>
      v is String && v.trim().isNotEmpty ? v : null;
}
