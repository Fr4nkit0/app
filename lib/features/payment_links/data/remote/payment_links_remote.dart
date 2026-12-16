import 'package:dio/dio.dart';

import 'package:app/features/payment_links/domain/models/payment_link.dart';
import 'package:app/features/payment_links/domain/payment_link_failure.dart';

/// Creates, reads and cancels Mercado Pago payment links on the server
/// (S5). Every method throws a [PaymentLinkFailure].
abstract class PaymentLinksRemote {
  /// A link for the customer [serverCustomerId]: what is left of the sale
  /// [saleUuid] (its client uuid), or [amount] of their balance.
  Future<PaymentLink> create({
    required int serverCustomerId,
    required PaymentLinkPurpose purpose,
    String? saleUuid,
    int? amount,
  });

  Future<PaymentLink> fetch(String uuid);

  Future<PaymentLink> cancel(String uuid);
}

/// [PaymentLinksRemote] over the app's API client.
class DioPaymentLinksRemote implements PaymentLinksRemote {
  DioPaymentLinksRemote(this._dio);

  /// Read at each request: building the client may fail (no server set).
  final Dio Function() _dio;

  @override
  Future<PaymentLink> create({
    required int serverCustomerId,
    required PaymentLinkPurpose purpose,
    String? saleUuid,
    int? amount,
  }) => _send(
    (dio) => dio.post<dynamic>(
      '/payment-links',
      data: {
        'customer_id': serverCustomerId,
        'purpose': purpose.wire,
        'sale_uuid': ?saleUuid,
        'amount': ?amount,
      },
    ),
  );

  @override
  Future<PaymentLink> fetch(String uuid) =>
      _send((dio) => dio.get<dynamic>('/payment-links/$uuid'));

  @override
  Future<PaymentLink> cancel(String uuid) =>
      _send((dio) => dio.post<dynamic>('/payment-links/$uuid/cancel'));

  Future<PaymentLink> _send(
    Future<Response<dynamic>> Function(Dio dio) request,
  ) async {
    final Response<dynamic> response;
    try {
      response = await request(_dio());
    } on DioException catch (e) {
      throw _failureOf(e);
    } catch (_) {
      throw const PaymentLinkUnavailable();
    }
    try {
      return _linkOf(response.data);
    } on PaymentLinkFailure {
      rethrow;
    } catch (_) {
      // A body with another shape: missing keys, other types, bad dates.
      throw const PaymentLinkUnavailable();
    }
  }

  static PaymentLinkFailure _failureOf(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionError ||
          DioExceptionType.connectionTimeout ||
          DioExceptionType.sendTimeout ||
          DioExceptionType.receiveTimeout:
        return const PaymentLinkOffline();
      case _:
        break;
    }
    final body = e.response?.data;
    final json = body is Map ? body : const <dynamic, dynamic>{};
    switch (json['error_code']) {
      case 'SALE_NOT_SYNCED':
        return const PaymentLinkSaleNotSynced();
      case 'MERCADOPAGO_DISABLED':
        return const PaymentLinkDisabled();
    }
    if (e.response?.statusCode == 422) {
      final message = json['message'];
      return PaymentLinkRejected(
        message is String && message.isNotEmpty ? message : null,
      );
    }
    return const PaymentLinkUnavailable();
  }

  static PaymentLink _linkOf(Object? body) {
    var json = body as Map;
    // Laravel resources wrap the record in "data".
    if (json['data'] case final Map data) json = data;

    final status = PaymentLinkStatus.fromWire(json['status']);
    final payment = json['payment'];
    if (status == PaymentLinkStatus.paid && payment is! Map) {
      throw const PaymentLinkUnavailable();
    }
    final expiresAt = json['expires_at'];
    return PaymentLink(
      uuid: json['uuid'] as String,
      initPoint: json['init_point'] as String,
      amount: _pesos(json['amount']),
      status: status,
      expiresAt: expiresAt is String ? DateTime.parse(expiresAt) : null,
      payment: payment is Map
          ? _paymentOf(payment, customerBalance: json['customer_balance'])
          : null,
    );
  }

  static PaidLinkPayment _paymentOf(
    Map<dynamic, dynamic> json, {
    Object? customerBalance,
  }) {
    final transferDate = json['transfer_date'];
    return PaidLinkPayment(
      serverId: json['id'] as int,
      amount: _pesos(json['amount']),
      paidAt: DateTime.parse(json['paid_at'] as String),
      transferDate: transferDate is String
          ? _dayOf(DateTime.parse(transferDate))
          : null,
      needsReview: json['needs_review'] == true,
      customerBalance: customerBalance == null ? null : _pesos(customerBalance),
    );
  }

  /// Money from the server (a number or a decimal string such as
  /// "1500.00") in whole pesos.
  static int _pesos(Object? value) =>
      (value is num ? value : num.parse(value as String)).round();

  /// The calendar day [date] names, whatever its time or zone.
  static DateTime _dayOf(DateTime date) =>
      DateTime(date.year, date.month, date.day);
}
