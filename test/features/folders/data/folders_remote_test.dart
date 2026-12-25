import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/folders/data/remote/folders_remote.dart';
import 'package:app/features/folders/domain/folders_failure.dart';

import '../../../support/fake_http_adapter.dart';
import '../folders_fixture.dart';

/// S6 (L9): the client of GET /sync/folders reads the six days of the
/// driver's folders as the server orders them, and turns each failure into
/// one the driver can read.
void main() {
  DioFoldersRemote remoteAnswering(FakeHandler handler, {List<Uri>? asked}) {
    final dio = Dio(BaseOptions(baseUrl: 'https://marilin.test/api/v1'))
      ..httpClientAdapter = FakeHttpAdapter((options) {
        asked?.add(options.uri);
        return handler(options);
      });
    return DioFoldersRemote(() => dio);
  }

  group('the contract', () {
    test('asks GET /sync/folders without parameters', () async {
      final asked = <Uri>[];
      await remoteAnswering(
        (_) => FakeHttpAdapter.json(200, foldersBody()),
        asked: asked,
      ).fetch();

      expect(asked.single.path, '/api/v1/sync/folders');
      expect(asked.single.queryParameters, isEmpty);
    });

    test('keeps all six days in order with their customers in the '
        'server order', () {
      final days = parseFolders(foldersBody());

      expect([for (final d in days) d.dayOfWeek], [1, 2, 3, 4, 5, 6]);
      expect(
        [
          for (final d in days)
            [for (final c in d.customers) (c.order, c.serverCustomerId)],
        ],
        [
          [(1, 11), (2, 12), (3, 13)],
          <(int, int)>[],
          [(1, 14), (2, 11)],
          <(int, int)>[],
          [(1, 15)],
          <(int, int)>[],
        ],
      );
    });

    test('reads every field of a customer, with null street, '
        'neighborhood and window', () {
      final monday = parseFolders(foldersBody()).first.customers;

      final ana = monday[0];
      expect(
        (
          ana.name,
          ana.placed,
          ana.street,
          ana.neighborhood,
          ana.windowStart,
          ana.windowEnd,
          ana.localCustomerId,
        ),
        ('Ana Pérez', true, 'Belgrano 1200', 'Centro', '09:00', '12:00', null),
      );
      final kiosco = monday[1];
      expect((kiosco.windowStart, kiosco.windowEnd), ('14:00', null));
      expect(kiosco.neighborhood, isNull);
      final bruno = monday[2];
      expect(
        (bruno.placed, bruno.street, bruno.windowStart, bruno.windowEnd),
        (false, null, null, null),
      );
    });

    test('reads last_change as an object or null', () {
      final days = parseFolders(foldersBody());

      final monday = days[0].lastChange!;
      expect((monday.by, monday.source), ('Marta', 'web'));
      expect(monday.at, DateTime.parse('2026-12-20T21:30:00Z'));
      expect(days[1].lastChange, isNull);
    });

    test('a driver without customers gets six empty days', () {
      final days = parseFolders(emptyFoldersBody());

      expect([for (final d in days) d.dayOfWeek], [1, 2, 3, 4, 5, 6]);
      expect(days.every((d) => d.customers.isEmpty), isTrue);
    });

    test('a body without the days is unavailable', () {
      expect(
        () => parseFolders({'data': null}),
        throwsA(isA<FoldersUnavailable>()),
      );
      expect(
        () => parseFolders({
          'data': {
            'days': [
              {'day_of_week': 'x'},
            ],
          },
        }),
        throwsA(isA<FoldersUnavailable>()),
      );
    });
  });

  group('failures', () {
    Future<Object?> failureOf(FakeHandler handler) async {
      try {
        await remoteAnswering(handler).fetch();
      } catch (e) {
        return e;
      }
      return null;
    }

    test('401 and 403 are forbidden, with their copy', () async {
      final unauthenticated = await failureOf(
        (_) => FakeHttpAdapter.json(401, {'message': 'Unauthenticated.'}),
      );
      final notDriver = await failureOf(
        (_) => FakeHttpAdapter.json(403, {
          'message': 'Authenticated user is not an active driver.',
        }),
      );

      expect(unauthenticated, isA<FoldersForbidden>());
      expect(notDriver, isA<FoldersForbidden>());
      expect(
        (notDriver! as FoldersFailure).message,
        'No tenés permiso para ver tus carpetas.',
      );
    });

    test('no connection is offline', () async {
      final failure = await failureOf(
        (options) => throw DioException.connectionError(
          requestOptions: options,
          reason: 'no signal',
        ),
      );

      expect(failure, isA<FoldersOffline>());
      expect(
        (failure! as FoldersFailure).message,
        'Sin conexión: se muestran las carpetas guardadas.',
      );
    });

    test('a server error is unavailable', () async {
      final failure = await failureOf(
        (_) => FakeHttpAdapter.json(500, {'message': 'Server Error'}),
      );

      expect(failure, isA<FoldersUnavailable>());
      expect(
        (failure! as FoldersFailure).message,
        'No pudimos actualizar las carpetas.',
      );
    });
  });
}
