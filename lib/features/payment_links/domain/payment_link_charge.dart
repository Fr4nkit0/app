import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:app/features/payment_links/data/remote/payment_links_remote.dart';
import 'package:app/features/payment_links/domain/models/payment_link.dart';
import 'package:app/features/payment_links/domain/payment_link_failure.dart';

/// What a Mercado Pago link is asked to charge: the customer's balance (or
/// [amount] of it), or what is left to pay of the sale [saleId].
@immutable
class PaymentLinkRequest {
  /// [amount] of the customer's debt.
  const PaymentLinkRequest.balance({
    required this.customerId,
    required int this.amount,
  }) : saleId = null;

  /// What the sale [saleId] still owes; [amount] is what the app expects
  /// that to be, shown until the server answers.
  const PaymentLinkRequest.sale({
    required this.customerId,
    required String this.saleId,
    this.amount,
  });

  /// Local customer id.
  final String customerId;

  /// Local sale id, which is its client uuid on the server.
  final String? saleId;

  final int? amount;

  /// The same [amount] charged to the customer's account, tied to no sale:
  /// what a sale the server does not have yet falls back to (S11).
  PaymentLinkRequest get onAccount =>
      PaymentLinkRequest.balance(customerId: customerId, amount: amount!);
}

/// Where the charge of a [PaymentLinkRequest] stands.
sealed class PaymentLinkChargeState {
  const PaymentLinkChargeState();
}

/// The link is being created.
final class PaymentLinkCreating extends PaymentLinkChargeState {
  const PaymentLinkCreating();
}

/// The link could not be created.
final class PaymentLinkCreationFailed extends PaymentLinkChargeState {
  const PaymentLinkCreationFailed(this.failure);

  final PaymentLinkFailure failure;
}

/// The link exists and is not paid: [PaymentLink.status] says whether it
/// still waits for the customer, expired or was cancelled.
final class PaymentLinkOpen extends PaymentLinkChargeState {
  const PaymentLinkOpen(this.link, {this.cancelling = false, this.problem});

  final PaymentLink link;

  /// The cancellation was sent and has not answered yet.
  final bool cancelling;

  /// Why the last cancellation failed.
  final PaymentLinkFailure? problem;
}

/// Mercado Pago confirmed the transfer and it is stored on the device.
final class PaymentLinkPaid extends PaymentLinkChargeState {
  const PaymentLinkPaid(this.link, this.payment);

  final PaymentLink link;
  final PaidLinkPayment payment;
}

/// Charges a [PaymentLinkRequest] with a Mercado Pago link: creates it,
/// asks the server for its status every [pollEvery] while it is listened
/// to and stores the confirmed transfer when it is paid (S6, S7).
///
/// [state] is the only output. [start] once, [dispose] when the screen
/// goes: the link stays alive on the server (S6).
class PaymentLinkCharge {
  PaymentLinkCharge({
    required this.request,
    required PaymentLinksRemote remote,
    required Future<int?> Function(String customerId) serverCustomerId,
    required Future<void> Function() pushPending,
    required Future<void> Function(
      PaymentLinkRequest request,
      PaidLinkPayment payment,
    )
    storePaid,
    this.pollEvery = const Duration(seconds: 4),
  }) : _remote = remote,
       _serverCustomerId = serverCustomerId,
       _pushPending = pushPending,
       _storePaid = storePaid;

  final PaymentLinkRequest request;
  final Duration pollEvery;

  /// What the current link charges: [request], or its
  /// [PaymentLinkRequest.onAccount] when the sale could not be charged
  /// (S11). The paid payment is stored as this one says.
  late PaymentLinkRequest _charged = request;

  final PaymentLinksRemote _remote;
  final Future<int?> Function(String customerId) _serverCustomerId;
  final Future<void> Function() _pushPending;
  final Future<void> Function(PaymentLinkRequest, PaidLinkPayment) _storePaid;

  final _state = ValueNotifier<PaymentLinkChargeState>(
    const PaymentLinkCreating(),
  );
  Timer? _timer;
  bool _polling = false;
  bool _disposed = false;

  ValueListenable<PaymentLinkChargeState> get state => _state;

  /// Creates the link and starts following it. Also retries after a
  /// [PaymentLinkCreationFailed].
  Future<void> start() async {
    _set(const PaymentLinkCreating());
    final PaymentLink link;
    try {
      link = await _create();
    } on PaymentLinkFailure catch (failure) {
      _set(PaymentLinkCreationFailed(failure));
      return;
    } catch (_) {
      _set(const PaymentLinkCreationFailed(PaymentLinkUnavailable()));
      return;
    }
    try {
      await _take(link);
    } catch (_) {
      // Paid already and its payment could not be stored: the link exists,
      // so it is followed and the next look stores it.
      _set(
        PaymentLinkOpen(
          PaymentLink(
            uuid: link.uuid,
            initPoint: link.initPoint,
            amount: link.amount,
            status: PaymentLinkStatus.pending,
            expiresAt: link.expiresAt,
          ),
        ),
      );
    }
    if (_state.value is! PaymentLinkPaid) _follow();
  }

  /// Cancels the link on the server. A link that is no longer waiting, or
  /// a cancellation already on its way, is left alone.
  Future<void> cancel() async {
    final current = _state.value;
    if (current is! PaymentLinkOpen ||
        current.cancelling ||
        current.link.status != PaymentLinkStatus.pending) {
      return;
    }
    _set(PaymentLinkOpen(current.link, cancelling: true));
    try {
      await _take(await _remote.cancel(current.link.uuid));
    } on PaymentLinkFailure catch (failure) {
      _settleCancel(current.link, failure);
    } catch (_) {
      _settleCancel(current.link, const PaymentLinkUnavailable());
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _state.dispose();
  }

  Future<PaymentLink> _create() async {
    final serverCustomerId = await _serverCustomerId(request.customerId);
    if (serverCustomerId == null) {
      // A customer created on the device: the push may bring its id.
      await _pushPending();
    }
    final customerId =
        serverCustomerId ?? await _serverCustomerId(request.customerId);
    if (customerId == null) throw const PaymentLinkNotSynced();

    _charged = request;
    if (request.saleId == null) {
      return _remote.create(
        serverCustomerId: customerId,
        purpose: PaymentLinkPurpose.balance,
        amount: request.amount,
      );
    }

    Future<PaymentLink> createForSale() => _remote.create(
      serverCustomerId: customerId,
      purpose: PaymentLinkPurpose.sale,
      saleUuid: request.saleId,
    );

    try {
      return await createForSale();
    } on PaymentLinkSaleNotSynced {
      // The sale is still on the device: push it and ask once more (S8).
      await _pushPending();
    }
    try {
      return await createForSale();
    } on PaymentLinkSaleNotSynced {
      // The push holds the sale back until its visit closes: charge the
      // same amount on the customer's account instead (S11). The debt
      // goes down all the same; the payment is tied to no sale.
      if (request.amount == null) rethrow;
    }
    final link = await _remote.create(
      serverCustomerId: customerId,
      purpose: PaymentLinkPurpose.free,
      amount: request.amount,
    );
    _charged = request.onAccount;
    return link;
  }

  void _follow() {
    _timer?.cancel();
    if (_disposed) return;
    _timer = Timer.periodic(pollEvery, (_) => _poll());
  }

  Future<void> _poll() async {
    final current = _state.value;
    if (_polling || current is! PaymentLinkOpen || current.cancelling) return;
    _polling = true;
    try {
      await _take(await _remote.fetch(current.link.uuid));
    } catch (_) {
      // A failed look changes nothing: the next one asks again.
    } finally {
      _polling = false;
    }
  }

  /// Makes [link] the current one; a paid one is stored first and stops
  /// the following. An expired or cancelled one is still followed: it may
  /// turn paid (L6).
  Future<void> _take(PaymentLink link) async {
    if (_disposed || _state.value is PaymentLinkPaid) return;
    final payment = link.payment;
    if (link.status == PaymentLinkStatus.paid && payment != null) {
      // A failed store keeps the following: the next look stores it.
      await _storePaid(_charged, payment);
      _timer?.cancel();
      _set(PaymentLinkPaid(link, payment));
      return;
    }
    _set(PaymentLinkOpen(link));
  }

  void _settleCancel(PaymentLink link, PaymentLinkFailure failure) {
    final current = _state.value;
    // A look that answered meanwhile may already know better.
    if (current is PaymentLinkOpen && current.cancelling) {
      _set(PaymentLinkOpen(link, problem: failure));
    }
  }

  void _set(PaymentLinkChargeState next) {
    if (_disposed) return;
    _state.value = next;
  }
}
