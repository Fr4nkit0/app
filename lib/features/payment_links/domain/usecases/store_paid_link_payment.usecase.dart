import 'package:uuid/uuid.dart';

import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/payment_links/data/repositories/paid_link_payment_repository.dart';
import 'package:app/features/payment_links/domain/models/payment_link.dart';
import 'package:app/features/payment_links/domain/payment_link_charge.dart';
import 'package:app/features/payments/domain/transfer_date.dart';

String _uuidV4() => const Uuid().v4();

/// Stores the transfer Mercado Pago confirmed for a paid link as a TRANSFER
/// payment of the customer (and the sale) it charged (S1, S7).
class StorePaidLinkPaymentUseCase {
  const StorePaidLinkPaymentUseCase({
    required PaidLinkPaymentRepository repository,
    required TransactionRunner transaction,
    String Function() newId = _uuidV4,
  }) : _repository = repository,
       _transaction = transaction,
       _newId = newId;

  final PaidLinkPaymentRepository _repository;
  final TransactionRunner _transaction;
  final String Function() _newId;

  /// Writes [payment], its ledger entry and the customer's balance as the
  /// server reports it in one unit of work; never queues it for push. A payment already on the
  /// device by its server id (stored by an earlier look, or downloaded) is
  /// left as it is.
  Future<void> execute(PaymentLinkRequest request, PaidLinkPayment payment) =>
      _transaction(() async {
        if (await _repository.hasPayment(payment.serverId)) return;
        final transferDate = payment.transferDate;
        await _repository.store(
          PaidLinkPaymentRecord(
            paymentId: _newId(),
            serverId: payment.serverId,
            customerId: request.customerId,
            amount: payment.amount,
            paidAt: payment.paidAt.toLocal(),
            saleId: request.saleId,
            transferDate: transferDate == null
                ? null
                : TransferDate.dayOf(transferDate),
            customerBalance: payment.customerBalance,
          ),
        );
      });
}
