import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/network/dio_client.dart';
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
        storePaid: store.execute,
      );
    });
