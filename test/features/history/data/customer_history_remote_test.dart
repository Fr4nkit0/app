import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/history/data/remote/customer_history_remote.dart';
import 'package:app/features/history/domain/customer_history_failure.dart';

import '../../../support/fake_http_adapter.dart';
import 'customer_history_fixture.dart';

/// S3 (L5): the client of GET /sync/customers/{id}/history reads every list
/// of a page and turns each failure into one the driver can read.
void main() {
  group('a page of the contract', () {
    test('keeps every record of every list, with its kind, ids, local '
        'instant and links', () {
      final page = parsedFixture();

      expect(
        [for (final r in page.records) (r.kind, r.serverId)],
        [
          (DownloadedRecordKind.visit, 501),
          (DownloadedRecordKind.visit, 503),
          (DownloadedRecordKind.visit, 502),
          (DownloadedRecordKind.sale, 602),
          (DownloadedRecordKind.sale, 601),
          (DownloadedRecordKind.payment, 701),
          (DownloadedRecordKind.containerMovement, 805),
          (DownloadedRecordKind.containerMovement, 804),
          (DownloadedRecordKind.containerMovement, 802),
          (DownloadedRecordKind.containerMovement, 801),
          (DownloadedRecordKind.rentalDelivery, 901),
          (DownloadedRecordKind.balanceCorrection, 1001),
        ],
      );
      final byId = {for (final r in page.records) r.serverId: r};
      expect(byId[501]!.occurredAt, local('2026-11-20T12:00:00Z'));
      expect(byId[501]!.clientUuid, 'visit-uuid-501');
      expect(byId[601]!.occurredAt, local('2026-11-20T12:05:00Z'));
      expect(byId[601]!.serverVisitId, 501);
      expect(byId[701]!.occurredAt, local('2026-11-20T12:06:00Z'));
      expect([byId[701]!.serverVisitId, byId[701]!.serverSaleId], [501, 601]);
      expect(byId[802]!.occurredAt, local('2026-11-20T12:05:30Z'));
      expect(byId[802]!.serverSaleId, 601);
      expect(byId[901]!.occurredAt, local('2026-11-18T15:00:00Z'));
      expect(byId[901]!.serverVisitId, isNull);
      expect(byId[1001]!.occurredAt, local('2026-11-20T12:15:00Z'));
      expect(byId[1001]!.serverVisitId, 501);
      expect(byId[1001]!.payload['difference'], '2.00');
    });

    test('keeps a cancelled sale with its status and reason', () {
      final sale = parsedFixture().records.firstWhere((r) => r.serverId == 602);

      expect(sale.payload['status'], 'cancelled');
      expect(sale.payload['cancellation_reason'], 'Error de carga');
      expect(sale.listed, isTrue);
    });

    test('keeps both records that tie at the page edge and the cursor '
        'as-is', () {
      final page = parsedFixture();

      final atEdge = page.records.where(
        (r) => r.occurredAt == local('2026-11-10T09:00:00Z'),
      );
      expect([for (final r in atEdge) r.serverId], [503, 502]);
      expect(page.nextBefore, '2026-11-10T09:00:00Z');
    });

    test('lists deliveries and returns but not a reversal', () {
      final listed = {
        for (final r in parsedFixture().records)
          if (r.kind == DownloadedRecordKind.containerMovement)
            r.serverId: (r.listed, r.reversesServerId),
      };

      expect(listed, {
        805: (false, 804),
        804: (true, null),
        802: (true, null),
        801: (true, null),
      });
    });

    test('the oldest page has no cursor', () {
      expect(CustomerHistoryPage.fromJson(emptyHistoryPage()).nextBefore, null);
      expect(CustomerHistoryPage.fromJson(emptyHistoryPage()).records, isEmpty);
    });

    test('a body without data is a failure, not a crash', () {
      expect(
        () => CustomerHistoryPage.fromJson({'message': 'x'}),
        throwsA(isA<CustomerHistoryUnavailable>()),
      );
      expect(
        () => CustomerHistoryPage.fromJson({
          'data': {
            'visits': [
              {'id': 1},
            ],
          },
        }),
        throwsA(isA<CustomerHistoryUnavailable>()),
      );
    });
  });

  group('the request', () {
    late FakeHttpAdapter adapter;
    late DioCustomerHistoryRemote remote;

    void answer(FakeHandler handler) {
      adapter = FakeHttpAdapter(handler);
      final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
        ..httpClientAdapter = adapter;
      remote = DioCustomerHistoryRemote(() => dio);
    }

    test('asks for the newest 50 with no cursor', () async {
      answer((_) => FakeHttpAdapter.json(200, historyPageFixture()));

      final page = await remote.fetchPage(10);

      final request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.path, '/sync/customers/10/history');
      expect(request.queryParameters, {'size': 50});
      expect(page.records, hasLength(12));
    });

    test('passes the cursor back as-is', () async {
      answer((_) => FakeHttpAdapter.json(200, emptyHistoryPage()));

      await remote.fetchPage(10, before: '2026-11-10T09:00:00Z');

      expect(adapter.requests.single.queryParameters, {
        'before': '2026-11-10T09:00:00Z',
        'size': 50,
      });
    });

    for (final (status, failure, message) in [
      (
        404,
        isA<CustomerHistoryNotFound>(),
        'Este cliente no está en tus rutas: no se puede descargar su '
            'historial.',
      ),
      (
        403,
        isA<CustomerHistoryForbidden>(),
        'No tenés permiso para ver el historial de este cliente.',
      ),
      (
        422,
        isA<CustomerHistoryRejected>(),
        'El servidor no aceptó el pedido del historial.',
      ),
      (500, isA<CustomerHistoryUnavailable>(), unavailableHistoryMessage),
    ]) {
      test('a $status answer is a failure with its own copy', () async {
        answer((_) => FakeHttpAdapter.json(status, {'message': 'x'}));

        final error = await remote
            .fetchPage(10)
            .then<Object?>((_) => null, onError: (Object e) => e);

        expect(error, failure);
        expect(customerHistoryFailureMessage(error!), message);
      });
    }

    test('no connection is the offline failure', () async {
      answer(
        (options) => throw DioException.connectionError(
          requestOptions: options,
          reason: 'no route',
        ),
      );

      final error = await remote
          .fetchPage(10)
          .then<Object?>((_) => null, onError: (Object e) => e);

      expect(error, isA<CustomerHistoryOffline>());
      expect(
        customerHistoryFailureMessage(error!),
        'Sin conexión: se muestra lo guardado en el teléfono',
      );
    });

    test('a client that cannot be built fails like an unavailable '
        'server', () async {
      final remote = DioCustomerHistoryRemote(
        () => throw StateError('API_BASE_URL is not set'),
      );

      await expectLater(
        remote.fetchPage(10),
        throwsA(isA<CustomerHistoryUnavailable>()),
      );
    });
  });
}
