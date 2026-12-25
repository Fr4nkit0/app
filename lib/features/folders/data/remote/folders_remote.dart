import 'package:dio/dio.dart';

import 'package:app/features/folders/domain/folders_failure.dart';
import 'package:app/features/folders/domain/models/folder.dart';

/// Reads the body of GET /sync/folders (L9):
/// `{data: {days: [{day_of_week, last_change, customers: [...]}]}}`.
///
/// Days and customers keep the server's order. Throws [FoldersUnavailable]
/// when the body does not have that shape.
List<FolderDay> parseFolders(Object? body) {
  try {
    final data = (body! as Map)['data'] as Map;
    return [for (final day in data['days'] as List) _day(day as Map)];
  } on TypeError {
    throw const FoldersUnavailable();
  } on FormatException {
    throw const FoldersUnavailable();
  }
}

FolderDay _day(Map json) => FolderDay(
  dayOfWeek: json['day_of_week'] as int,
  lastChange: _lastChange(json['last_change']),
  customers: [for (final c in json['customers'] as List) _customer(c as Map)],
);

FolderLastChange? _lastChange(Object? json) {
  if (json == null) return null;
  final change = json as Map;
  final by = change['by'];
  return FolderLastChange(
    at: DateTime.parse(change['at'] as String),
    by: switch (by) {
      final String name => name,
      {'name': final String name} => name,
      _ => null,
    },
    source: change['source'] as String?,
  );
}

FolderCustomer _customer(Map json) => FolderCustomer(
  serverCustomerId: json['customer_id'] as int,
  order: json['order'] as int,
  placed: json['placed'] as bool,
  name: json['name'] as String,
  street: json['street'] as String?,
  neighborhood: json['neighborhood'] as String?,
  windowStart: json['window_start'] as String?,
  windowEnd: json['window_end'] as String?,
);

/// Downloads the driver's weekly folders (S6).
abstract class FoldersRemote {
  /// The whole snapshot, all six days. Throws a [FoldersFailure].
  Future<List<FolderDay>> fetch();
}

/// [FoldersRemote] over the app's API client, which already renews an
/// expired token and ends the session when the server rejects it.
class DioFoldersRemote implements FoldersRemote {
  DioFoldersRemote(this._dio);

  /// Read at each request: building the client may fail (no server set).
  final Dio Function() _dio;

  @override
  Future<List<FolderDay>> fetch() async {
    final Response<dynamic> response;
    try {
      response = await _dio().get<dynamic>('/sync/folders');
    } on DioException catch (e) {
      throw _failureOf(e);
    } catch (_) {
      throw const FoldersUnavailable();
    }
    return parseFolders(response.data);
  }

  static FoldersFailure _failureOf(DioException e) => switch (e) {
    DioException(
      type: DioExceptionType.connectionError ||
          DioExceptionType.connectionTimeout ||
          DioExceptionType.sendTimeout ||
          DioExceptionType.receiveTimeout,
    ) =>
      const FoldersOffline(),
    DioException(response: Response(statusCode: 401 || 403)) =>
      const FoldersForbidden(),
    _ => const FoldersUnavailable(),
  };
}
