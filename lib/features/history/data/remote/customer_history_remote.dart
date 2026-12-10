import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'package:app/features/history/domain/customer_history_failure.dart';

typedef HistoryJson = Map<String, dynamic>;

/// The kinds of record the server history of a customer carries, by the
/// list of the response they come in.
enum DownloadedRecordKind {
  visit('visit', 'visits', 'arrived_at'),
  sale('sale', 'sales', 'date'),
  payment('payment', 'payments', 'paid_at'),
  containerMovement('container_movement', 'container_movements', 'created_at'),
  rentalDelivery('rental_delivery', 'rental_deliveries', 'date'),
  balanceCorrection(
    'balance_correction',
    'balance_corrections',
    'corrected_at',
  );

  const DownloadedRecordKind(this.wireName, this.listName, this.instantField);

  /// How the cache stores it.
  final String wireName;

  /// The list of the response's `data` it comes in.
  final String listName;

  /// The field holding when it happened, by which the server orders it.
  final String instantField;

  static DownloadedRecordKind fromWire(String value) =>
      values.firstWhere((k) => k.wireName == value);
}

/// One record of a downloaded history page, with the links the history
/// needs read out of its JSON.
@immutable
class DownloadedRecord {
  const DownloadedRecord({
    required this.kind,
    required this.serverId,
    required this.occurredAt,
    required this.payload,
    this.clientUuid,
    this.serverVisitId,
    this.serverSaleId,
    this.reversesServerId,
    this.listed = true,
  });

  /// Reads a record of [kind]'s list; the instant is turned to local time.
  factory DownloadedRecord.fromJson(DownloadedRecordKind kind, HistoryJson j) {
    final reverses = _int(j['reverses_movement_id']);
    return DownloadedRecord(
      kind: kind,
      serverId: _int(j['id'])!,
      clientUuid: j['client_uuid'] as String?,
      occurredAt: DateTime.parse(j[kind.instantField] as String).toLocal(),
      payload: j,
      serverVisitId: _int(j['visit_id']),
      serverSaleId: _int(j['sale_id']),
      reversesServerId: reverses,
      listed:
          kind != DownloadedRecordKind.containerMovement ||
          (reverses == null && _listedMovements.contains(j['movement_type'])),
    );
  }

  static const _listedMovements = {'DELIVERED', 'RETURNED'};

  final DownloadedRecordKind kind;
  final int serverId;
  final String? clientUuid;
  final DateTime occurredAt;
  final HistoryJson payload;
  final int? serverVisitId;
  final int? serverSaleId;
  final int? reversesServerId;

  /// Whether the history lists it: a reversal only undoes another movement,
  /// and only deliveries and returns of containers are listed.
  final bool listed;

  static int? _int(Object? v) => switch (v) {
    final int i => i,
    final num n => n.toInt(),
    final String s => int.tryParse(s),
    _ => null,
  };
}

/// One page of a customer's server history: the records of every list, and
/// the cursor of the next older page.
@immutable
class CustomerHistoryPage {
  const CustomerHistoryPage({required this.records, this.nextBefore});

  /// Reads the response body `{data: {visits, sales, ...}, meta:
  /// {next_before}}`. Every record of every list is kept: a page may hold
  /// more than the asked size when records tie at its edge.
  factory CustomerHistoryPage.fromJson(Object? body) {
    if (body is! Map) throw const CustomerHistoryUnavailable();
    final data = body['data'];
    final meta = body['meta'];
    if (data is! Map) throw const CustomerHistoryUnavailable();
    try {
      return CustomerHistoryPage(
        records: [
          for (final kind in DownloadedRecordKind.values)
            for (final row in (data[kind.listName] as List?) ?? const [])
              DownloadedRecord.fromJson(
                kind,
                Map<String, dynamic>.from(row as Map),
              ),
        ],
        nextBefore: meta is Map ? meta['next_before'] as String? : null,
      );
    } on TypeError {
      throw const CustomerHistoryUnavailable();
    } on FormatException {
      throw const CustomerHistoryUnavailable();
    }
  }

  final List<DownloadedRecord> records;

  /// The server's cursor for the next older page, to pass back as-is; null
  /// when this is the oldest page.
  final String? nextBefore;
}

/// Reads a customer's history from the server, a page at a time (S3).
abstract class CustomerHistoryRemote {
  /// The page of [serverCustomerId]'s history older than [before] (the
  /// newest one when null). Throws a [CustomerHistoryFailure].
  Future<CustomerHistoryPage> fetchPage(int serverCustomerId, {String? before});
}

/// [CustomerHistoryRemote] over the app's API client.
class DioCustomerHistoryRemote implements CustomerHistoryRemote {
  DioCustomerHistoryRemote(this._dio);

  /// Read at each request: building the client may fail (no server set).
  final Dio Function() _dio;

  /// Records per list the server is asked for.
  static const pageSize = 50;

  @override
  Future<CustomerHistoryPage> fetchPage(
    int serverCustomerId, {
    String? before,
  }) async {
    final Response<dynamic> response;
    try {
      response = await _dio().get<dynamic>(
        '/sync/customers/$serverCustomerId/history',
        queryParameters: {'before': ?before, 'size': pageSize},
      );
    } on DioException catch (e) {
      throw _failureOf(e);
    } on CustomerHistoryFailure {
      rethrow;
    } catch (_) {
      throw const CustomerHistoryUnavailable();
    }
    return CustomerHistoryPage.fromJson(response.data);
  }

  static CustomerHistoryFailure _failureOf(DioException e) => switch (e) {
    DioException(
      type: DioExceptionType.connectionError ||
          DioExceptionType.connectionTimeout ||
          DioExceptionType.sendTimeout ||
          DioExceptionType.receiveTimeout,
    ) =>
      const CustomerHistoryOffline(),
    DioException(response: Response(statusCode: 404)) =>
      const CustomerHistoryNotFound(),
    DioException(response: Response(statusCode: 401 || 403)) =>
      const CustomerHistoryForbidden(),
    DioException(response: Response(statusCode: 422)) =>
      const CustomerHistoryRejected(),
    _ => const CustomerHistoryUnavailable(),
  };
}
