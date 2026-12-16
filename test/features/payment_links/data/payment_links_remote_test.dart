import 'dart:convert';

import 'package:app/features/payment_links/data/remote/payment_links_remote.dart';
import 'package:app/features/payment_links/domain/models/payment_link.dart';
import 'package:app/features/payment_links/domain/payment_link_failure.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_http_adapter.dart';

Map<String, dynamic> _link({
  String status = 'PENDING',
  Map<String, dynamic>? payment,
}) => {
  'uuid': 'link-1',
  'init_point': 'https://mp.test/checkout/link-1',
  'amount': '5400.00',
  'expires_at': '2026-12-17T10:00:00Z',
  'status': status,
  'payment': ?payment,
};

void main() {
  late FakeHttpAdapter adapter;

  DioPaymentLinksRemote remoteAnswering(FakeHandler handler) {
    adapter = FakeHttpAdapter(handler);
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = adapter;
    return DioPaymentLinksRemote(() => dio);
  }

  DioPaymentLinksRemote remoteFailing(int status, Map<String, dynamic> body) =>
      remoteAnswering((_) => FakeHttpAdapter.json(status, body));

  group('create', () {
    test('posts a sale link and reads the link back (S5)', () async {
      final remote = remoteAnswering((_) => FakeHttpAdapter.json(201, _link()));

      final link = await remote.create(
        serverCustomerId: 29,
        purpose: PaymentLinkPurpose.sale,
        saleUuid: 'sale-uuid',
      );

      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/payment-links');
      expect(request.data, {
        'customer_id': 29,
        'purpose': 'SALE',
        'sale_uuid': 'sale-uuid',
      });
      expect(link.uuid, 'link-1');
      expect(link.initPoint, 'https://mp.test/checkout/link-1');
      expect(link.amount, 5400);
      expect(link.expiresAt, DateTime.utc(2026, 12, 17, 10));
      expect(link.status, PaymentLinkStatus.pending);
      expect(link.payment, isNull);
    });

    test('posts a balance link with its amount (S5)', () async {
      final remote = remoteAnswering((_) => FakeHttpAdapter.json(201, _link()));

      await remote.create(
        serverCustomerId: 29,
        purpose: PaymentLinkPurpose.balance,
        amount: 5400,
      );

      expect(adapter.requests.single.data, {
        'customer_id': 29,
        'purpose': 'BALANCE',
        'amount': 5400,
      });
    });

    test('reads a link wrapped in "data"', () async {
      final remote = remoteAnswering(
        (_) => FakeHttpAdapter.json(201, {'data': _link()}),
      );

      final link = await remote.create(
        serverCustomerId: 29,
        purpose: PaymentLinkPurpose.balance,
      );

      expect(link.uuid, 'link-1');
    });

    test('409 SALE_NOT_SYNCED is PaymentLinkSaleNotSynced (S8)', () {
      final remote = remoteFailing(409, {'error_code': 'SALE_NOT_SYNCED'});

      expect(
        remote.create(
          serverCustomerId: 29,
          purpose: PaymentLinkPurpose.sale,
          saleUuid: 'sale-uuid',
        ),
        throwsA(isA<PaymentLinkSaleNotSynced>()),
      );
    });

    test('403 MERCADOPAGO_DISABLED is PaymentLinkDisabled (S8)', () {
      final remote = remoteFailing(403, {'error_code': 'MERCADOPAGO_DISABLED'});

      expect(
        remote.create(
          serverCustomerId: 29,
          purpose: PaymentLinkPurpose.balance,
        ),
        throwsA(isA<PaymentLinkDisabled>()),
      );
    });

    test('422 is PaymentLinkRejected with the server message', () {
      final remote = remoteFailing(422, {
        'message': 'El monto supera el saldo.',
      });

      expect(
        remote.create(
          serverCustomerId: 29,
          purpose: PaymentLinkPurpose.balance,
          amount: 999999,
        ),
        throwsA(
          isA<PaymentLinkRejected>().having(
            (f) => f.message,
            'message',
            'El monto supera el saldo.',
          ),
        ),
      );
    });

    test('a connection error is PaymentLinkOffline', () {
      final remote = remoteAnswering(
        (options) => throw DioException.connectionError(
          requestOptions: options,
          reason: 'no route',
        ),
      );

      expect(
        remote.create(
          serverCustomerId: 29,
          purpose: PaymentLinkPurpose.balance,
        ),
        throwsA(isA<PaymentLinkOffline>()),
      );
    });

    test('any other answer is PaymentLinkUnavailable', () {
      final remote = remoteFailing(500, {'message': 'boom'});

      expect(
        remote.create(
          serverCustomerId: 29,
          purpose: PaymentLinkPurpose.balance,
        ),
        throwsA(isA<PaymentLinkUnavailable>()),
      );
    });

    test('a body that is not a link is PaymentLinkUnavailable', () {
      final remote = remoteAnswering(
        (_) => ResponseBody.fromString(
          jsonEncode(['nope']),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        ),
      );

      expect(
        remote.create(
          serverCustomerId: 29,
          purpose: PaymentLinkPurpose.balance,
        ),
        throwsA(isA<PaymentLinkUnavailable>()),
      );
    });
  });

  group('fetch', () {
    test('reads a paid link with its payment (S5)', () async {
      final remote = remoteAnswering(
        (_) => FakeHttpAdapter.json(
          200,
          _link(
            status: 'PAID',
            payment: {
              'id': 901,
              'amount': '5400.00',
              'paid_at': '2026-12-16T13:05:00Z',
              'transfer_date': '2026-12-16',
              'payment_method_id': 2,
              'sale_id': 77,
              'customer_id': 29,
              'status': 'CONFIRMED',
              'needs_review': true,
              'source': 'MERCADOPAGO_LINK',
            },
          ),
        ),
      );

      final link = await remote.fetch('link-1');

      final request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.path, '/payment-links/link-1');
      expect(link.status, PaymentLinkStatus.paid);
      final payment = link.payment!;
      expect(payment.serverId, 901);
      expect(payment.amount, 5400);
      expect(payment.paidAt, DateTime.utc(2026, 12, 16, 13, 5));
      expect(payment.transferDate, DateTime(2026, 12, 16));
      expect(payment.needsReview, isTrue);
      expect(payment.customerBalance, isNull);
    });

    test('reads the customer balance of a paid link', () async {
      final remote = remoteAnswering(
        (_) => FakeHttpAdapter.json(200, {
          'data': {
            ..._link(
              status: 'PAID',
              payment: {
                'id': 901,
                'amount': '5400.00',
                'paid_at': '2026-12-16T13:05:00Z',
              },
            ),
            'customer_balance': '754200.00',
          },
        }),
      );

      final link = await remote.fetch('link-1');

      expect(link.payment!.customerBalance, 754200);
    });

    test('reads every status; an unknown one is pending', () async {
      Future<PaymentLinkStatus> statusOf(String wire) async =>
          (await remoteAnswering(
            (_) => FakeHttpAdapter.json(200, _link(status: wire)),
          ).fetch('link-1')).status;

      expect(await statusOf('PENDING'), PaymentLinkStatus.pending);
      expect(await statusOf('EXPIRED'), PaymentLinkStatus.expired);
      expect(await statusOf('CANCELLED'), PaymentLinkStatus.cancelled);
      expect(await statusOf('SOMETHING_NEW'), PaymentLinkStatus.pending);
    });

    test('a paid link without a payment is PaymentLinkUnavailable', () {
      final remote = remoteAnswering(
        (_) => FakeHttpAdapter.json(200, _link(status: 'PAID')),
      );

      expect(remote.fetch('link-1'), throwsA(isA<PaymentLinkUnavailable>()));
    });
  });

  group('cancel', () {
    test('posts the cancellation and reads the link back (S5)', () async {
      final remote = remoteAnswering(
        (_) => FakeHttpAdapter.json(200, _link(status: 'CANCELLED')),
      );

      final link = await remote.cancel('link-1');

      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/payment-links/link-1/cancel');
      expect(link.status, PaymentLinkStatus.cancelled);
    });
  });
}
