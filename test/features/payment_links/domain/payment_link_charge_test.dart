import 'package:app/features/payment_links/data/remote/payment_links_remote.dart';
import 'package:app/features/payment_links/domain/models/payment_link.dart';
import 'package:app/features/payment_links/domain/payment_link_charge.dart';
import 'package:app/features/payment_links/domain/payment_link_failure.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

PaymentLink _link(PaymentLinkStatus status, {PaidLinkPayment? payment}) =>
    PaymentLink(
      uuid: 'link-1',
      initPoint: 'https://mp.test/link-1',
      amount: 5400,
      status: status,
      payment: payment,
    );

final _payment = PaidLinkPayment(
  serverId: 901,
  amount: 5400,
  paidAt: DateTime.utc(2026, 12, 16, 13),
);

class _FakeRemote implements PaymentLinksRemote {
  /// Answers of [create], in order; a [PaymentLinkFailure] is thrown.
  final creates = <Object>[];

  /// Answers of [fetch], in order; the last one repeats.
  final fetches = <Object>[];
  Object cancelAnswer = _link(PaymentLinkStatus.cancelled);

  final createCalls = <Map<String, Object?>>[];
  final fetchCalls = <String>[];
  final cancelCalls = <String>[];

  static PaymentLink _answer(Object answer) =>
      answer is PaymentLink ? answer : throw answer;

  @override
  Future<PaymentLink> create({
    required int serverCustomerId,
    required PaymentLinkPurpose purpose,
    String? saleUuid,
    int? amount,
  }) async {
    createCalls.add({
      'customer': serverCustomerId,
      'purpose': purpose,
      'sale': saleUuid,
      'amount': amount,
    });
    return _answer(creates.removeAt(0));
  }

  @override
  Future<PaymentLink> fetch(String uuid) async {
    fetchCalls.add(uuid);
    return _answer(fetches.length > 1 ? fetches.removeAt(0) : fetches.first);
  }

  @override
  Future<PaymentLink> cancel(String uuid) async {
    cancelCalls.add(uuid);
    return _answer(cancelAnswer);
  }
}

void main() {
  late _FakeRemote remote;
  late int? serverCustomerId;
  late int pushes;
  late List<(PaymentLinkRequest, PaidLinkPayment)> stored;

  const balance = PaymentLinkRequest.balance(customerId: 'c-1', amount: 5400);
  const sale = PaymentLinkRequest.sale(customerId: 'c-1', saleId: 'sale-1');

  setUp(() {
    remote = _FakeRemote();
    serverCustomerId = 29;
    pushes = 0;
    stored = [];
  });

  PaymentLinkCharge chargeOf(PaymentLinkRequest request) => PaymentLinkCharge(
    request: request,
    remote: remote,
    serverCustomerId: (_) async => serverCustomerId,
    pushPending: () async => pushes++,
    storePaid: (request, payment) async => stored.add((request, payment)),
  );

  test('a balance request creates a BALANCE link with its amount', () async {
    remote.creates.add(_link(PaymentLinkStatus.pending));
    final charge = chargeOf(balance);
    addTearDown(charge.dispose);

    expect(charge.state.value, isA<PaymentLinkCreating>());
    await charge.start();

    expect(remote.createCalls.single, {
      'customer': 29,
      'purpose': PaymentLinkPurpose.balance,
      'sale': null,
      'amount': 5400,
    });
    final state = charge.state.value as PaymentLinkOpen;
    expect(state.link.uuid, 'link-1');
    expect(pushes, 0);
  });

  test('a sale request creates a SALE link by the sale uuid', () async {
    remote.creates.add(_link(PaymentLinkStatus.pending));
    final charge = chargeOf(sale);
    addTearDown(charge.dispose);

    await charge.start();

    expect(remote.createCalls.single, {
      'customer': 29,
      'purpose': PaymentLinkPurpose.sale,
      'sale': 'sale-1',
      'amount': null,
    });
  });

  test('SALE_NOT_SYNCED pushes pending changes and asks once more '
      '(S8)', () async {
    remote.creates
      ..add(const PaymentLinkSaleNotSynced())
      ..add(_link(PaymentLinkStatus.pending));
    final charge = chargeOf(sale);
    addTearDown(charge.dispose);

    await charge.start();

    expect(pushes, 1);
    expect(remote.createCalls, hasLength(2));
    expect(charge.state.value, isA<PaymentLinkOpen>());
  });

  test('a sale without its expected amount still not synced after the '
      'push fails (S8)', () async {
    remote.creates
      ..add(const PaymentLinkSaleNotSynced())
      ..add(const PaymentLinkSaleNotSynced());
    final charge = chargeOf(sale);
    addTearDown(charge.dispose);

    await charge.start();

    expect(pushes, 1);
    expect(remote.createCalls, hasLength(2));
    final state = charge.state.value as PaymentLinkCreationFailed;
    expect(state.failure, isA<PaymentLinkSaleNotSynced>());
  });

  group('a sale the push holds back (its visit is still open, S11)', () {
    const heldSale = PaymentLinkRequest.sale(
      customerId: 'c-1',
      saleId: 'sale-1',
      amount: 5400,
    );

    test('charges its amount on account with a FREE link', () async {
      remote.creates
        ..add(const PaymentLinkSaleNotSynced())
        ..add(const PaymentLinkSaleNotSynced())
        ..add(_link(PaymentLinkStatus.pending));
      final charge = chargeOf(heldSale);
      addTearDown(charge.dispose);

      await charge.start();

      expect(pushes, 1);
      expect(remote.createCalls, [
        {
          'customer': 29,
          'purpose': PaymentLinkPurpose.sale,
          'sale': 'sale-1',
          'amount': null,
        },
        {
          'customer': 29,
          'purpose': PaymentLinkPurpose.sale,
          'sale': 'sale-1',
          'amount': null,
        },
        {
          'customer': 29,
          'purpose': PaymentLinkPurpose.free,
          'sale': null,
          'amount': 5400,
        },
      ]);
      expect(charge.state.value, isA<PaymentLinkOpen>());
    });

    test('its payment is stored on account, not on the sale', () {
      fakeAsync((async) {
        remote.creates
          ..add(const PaymentLinkSaleNotSynced())
          ..add(const PaymentLinkSaleNotSynced())
          ..add(_link(PaymentLinkStatus.pending));
        remote.fetches.add(_link(PaymentLinkStatus.paid, payment: _payment));
        final charge = chargeOf(heldSale)..start();
        async.flushMicrotasks();

        async.elapse(const Duration(seconds: 4));

        expect(charge.state.value, isA<PaymentLinkPaid>());
        final storedRequest = stored.single.$1;
        expect(storedRequest.customerId, 'c-1');
        expect(storedRequest.saleId, isNull);
        expect(storedRequest.amount, 5400);
        charge.dispose();
      });
    });

    test('a FREE link that fails is reported as it is', () async {
      remote.creates
        ..add(const PaymentLinkSaleNotSynced())
        ..add(const PaymentLinkSaleNotSynced())
        ..add(const PaymentLinkDisabled());
      final charge = chargeOf(heldSale);
      addTearDown(charge.dispose);

      await charge.start();

      final state = charge.state.value as PaymentLinkCreationFailed;
      expect(state.failure, isA<PaymentLinkDisabled>());
    });

    test('a sale the server already has keeps its SALE link', () async {
      remote.creates.add(_link(PaymentLinkStatus.pending));
      final charge = chargeOf(heldSale);
      addTearDown(charge.dispose);

      await charge.start();

      expect(remote.createCalls.single['purpose'], PaymentLinkPurpose.sale);
      expect(pushes, 0);
    });
  });

  test('a customer without a server id is pushed first; still without '
      'one, no link is asked', () async {
    serverCustomerId = null;
    final charge = chargeOf(balance);
    addTearDown(charge.dispose);

    await charge.start();

    expect(pushes, 1);
    expect(remote.createCalls, isEmpty);
    final state = charge.state.value as PaymentLinkCreationFailed;
    expect(state.failure, isA<PaymentLinkNotSynced>());
  });

  test('a failed creation is reported and start retries it (S8)', () async {
    remote.creates
      ..add(const PaymentLinkDisabled())
      ..add(_link(PaymentLinkStatus.pending));
    final charge = chargeOf(balance);
    addTearDown(charge.dispose);

    await charge.start();
    final failed = charge.state.value as PaymentLinkCreationFailed;
    expect(failed.failure, isA<PaymentLinkDisabled>());

    await charge.start();
    expect(charge.state.value, isA<PaymentLinkOpen>());
  });

  test('the link is looked at every pollEvery; paid, its payment is '
      'stored once and the looking stops (S6, S7)', () {
    fakeAsync((async) {
      remote.creates.add(_link(PaymentLinkStatus.pending));
      remote.fetches
        ..add(_link(PaymentLinkStatus.pending))
        ..add(_link(PaymentLinkStatus.paid, payment: _payment));
      final charge = chargeOf(sale)..start();
      async.flushMicrotasks();

      async.elapse(const Duration(seconds: 3));
      expect(remote.fetchCalls, isEmpty);

      async.elapse(const Duration(seconds: 1));
      expect(remote.fetchCalls, ['link-1']);
      expect(charge.state.value, isA<PaymentLinkOpen>());

      async.elapse(const Duration(seconds: 4));
      final paid = charge.state.value as PaymentLinkPaid;
      expect(paid.payment.serverId, 901);
      expect(stored.single.$1, same(sale));
      expect(stored.single.$2.serverId, 901);

      async.elapse(const Duration(seconds: 20));
      expect(remote.fetchCalls, hasLength(2));
      expect(stored, hasLength(1));
      charge.dispose();
    });
  });

  test('an expired link is still looked at and may turn paid (L6)', () {
    fakeAsync((async) {
      remote.creates.add(_link(PaymentLinkStatus.pending));
      remote.fetches
        ..add(_link(PaymentLinkStatus.expired))
        ..add(_link(PaymentLinkStatus.paid, payment: _payment));
      final charge = chargeOf(balance)..start();
      async.flushMicrotasks();

      async.elapse(const Duration(seconds: 4));
      final open = charge.state.value as PaymentLinkOpen;
      expect(open.link.status, PaymentLinkStatus.expired);

      async.elapse(const Duration(seconds: 4));
      expect(charge.state.value, isA<PaymentLinkPaid>());
      expect(stored, hasLength(1));
      charge.dispose();
    });
  });

  test('a failed look keeps the link and the next one asks again', () {
    fakeAsync((async) {
      remote.creates.add(_link(PaymentLinkStatus.pending));
      remote.fetches
        ..add(const PaymentLinkOffline())
        ..add(_link(PaymentLinkStatus.paid, payment: _payment));
      final charge = chargeOf(balance)..start();
      async.flushMicrotasks();

      async.elapse(const Duration(seconds: 4));
      expect(charge.state.value, isA<PaymentLinkOpen>());

      async.elapse(const Duration(seconds: 4));
      expect(charge.state.value, isA<PaymentLinkPaid>());
      charge.dispose();
    });
  });

  test('a link created already paid is stored at once', () async {
    remote.creates.add(_link(PaymentLinkStatus.paid, payment: _payment));
    final charge = chargeOf(balance);
    addTearDown(charge.dispose);

    await charge.start();

    expect(charge.state.value, isA<PaymentLinkPaid>());
    expect(stored, hasLength(1));
  });

  test('a link created already paid whose payment cannot be stored is '
      'followed, not asked again', () {
    fakeAsync((async) {
      remote.creates.add(_link(PaymentLinkStatus.paid, payment: _payment));
      remote.fetches.add(_link(PaymentLinkStatus.paid, payment: _payment));
      var failing = true;
      final charge = PaymentLinkCharge(
        request: balance,
        remote: remote,
        serverCustomerId: (_) async => 29,
        pushPending: () async {},
        storePaid: (request, payment) async {
          if (failing) throw StateError('disk full');
          stored.add((request, payment));
        },
      )..start();
      async.flushMicrotasks();

      expect(charge.state.value, isA<PaymentLinkOpen>());

      failing = false;
      async.elapse(const Duration(seconds: 4));

      expect(charge.state.value, isA<PaymentLinkPaid>());
      expect(stored, hasLength(1));
      expect(remote.createCalls, hasLength(1));
      charge.dispose();
    });
  });

  test('cancel cancels the waiting link on the server (S6)', () async {
    remote.creates.add(_link(PaymentLinkStatus.pending));
    final charge = chargeOf(balance);
    addTearDown(charge.dispose);
    await charge.start();

    await charge.cancel();

    expect(remote.cancelCalls, ['link-1']);
    final open = charge.state.value as PaymentLinkOpen;
    expect(open.link.status, PaymentLinkStatus.cancelled);
    expect(open.cancelling, isFalse);

    // Nothing left to cancel.
    await charge.cancel();
    expect(remote.cancelCalls, hasLength(1));
  });

  test('a failed cancellation leaves the link waiting, with the '
      'problem', () async {
    remote.creates.add(_link(PaymentLinkStatus.pending));
    remote.cancelAnswer = const PaymentLinkOffline();
    final charge = chargeOf(balance);
    addTearDown(charge.dispose);
    await charge.start();

    await charge.cancel();

    final open = charge.state.value as PaymentLinkOpen;
    expect(open.link.status, PaymentLinkStatus.pending);
    expect(open.cancelling, isFalse);
    expect(open.problem, isA<PaymentLinkOffline>());
  });

  test('disposed, the link is no longer looked at', () {
    fakeAsync((async) {
      remote.creates.add(_link(PaymentLinkStatus.pending));
      remote.fetches.add(_link(PaymentLinkStatus.pending));
      final charge = chargeOf(balance)..start();
      async.flushMicrotasks();

      charge.dispose();
      async.elapse(const Duration(seconds: 20));

      expect(remote.fetchCalls, isEmpty);
      expect(remote.cancelCalls, isEmpty);
    });
  });
}
