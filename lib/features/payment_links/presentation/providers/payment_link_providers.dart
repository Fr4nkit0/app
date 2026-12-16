import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/network/dio_client.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/providers/online_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/payment_links/data/remote/payment_links_remote.dart';
import 'package:app/features/payment_links/data/repositories/paid_link_payment_repository.dart';
import 'package:app/features/payment_links/domain/payment_link_charge.dart';
import 'package:app/features/payment_links/domain/usecases/store_paid_link_payment.usecase.dart';
import 'package:app/features/sync/presentation/providers/sync_providers.dart';

/// The server's payment links API (S5). Tests override it.
final paymentLinksRemoteProvider = Provider<PaymentLinksRemote>(
  // The client is read at each request: building it may fail.
  (ref) => DioPaymentLinksRemote(() => ref.read(dioProvider)),
);

final paidLinkPaymentRepositoryProvider = Provider<PaidLinkPaymentRepository>(
  (ref) => DriftPaidLinkPaymentRepository(ref.watch(databaseProvider)),
);

/// Stores a paid link's transfer on the device (S7).
final storePaidLinkPaymentUseCaseProvider =
    Provider<StorePaidLinkPaymentUseCase>(
      (ref) => StorePaidLinkPaymentUseCase(
        repository: ref.watch(paidLinkPaymentRepositoryProvider),
        transaction: ref.watch(transactionRunnerProvider),
      ),
    );

/// Sends the pending changes, so the server knows a customer or a sale
/// created on the device before a link is asked for it (S8).
final paymentLinkPushPendingProvider = Provider<Future<void> Function()>(
  (ref) =>
      () async => ref.read(syncEngineProvider).runCycle(),
);

/// Builds the [PaymentLinkCharge] of a request; its owner starts and
/// disposes it.
final paymentLinkChargeFactoryProvider =
    Provider<PaymentLinkCharge Function(PaymentLinkRequest request)>((ref) {
      final remote = ref.watch(paymentLinksRemoteProvider);
      final repository = ref.watch(paidLinkPaymentRepositoryProvider);
      final pushPending = ref.watch(paymentLinkPushPendingProvider);
      final store = ref.watch(storePaidLinkPaymentUseCaseProvider);
      return (request) => PaymentLinkCharge(
        request: request,
        remote: remote,
        serverCustomerId: repository.serverCustomerId,
        pushPending: pushPending,
        storePaid: (request, payment) async {
          await store.execute(request, payment);
          // The server did not say the balance: a download brings it.
          if (payment.customerBalance == null) unawaited(pushPending());
        },
      );
    });

/// Whether a transfer can be charged with a Mercado Pago QR now (S2, S9):
/// [mercadoPagoLinksEnabledProvider] on and the device online, checked
/// once while it is watched. Without the flag the network is not asked.
final mercadoPagoAvailableProvider = FutureProvider.autoDispose<bool>(
  (ref) async =>
      ref.watch(mercadoPagoLinksEnabledProvider) &&
      await ref.watch(isOnlineProvider)(),
);
