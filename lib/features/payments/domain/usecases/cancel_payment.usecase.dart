import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/sales/domain/cancellation_reason.dart';
import 'package:app/features/sales/domain/same_day.dart';

class CancelPaymentUseCase {
  CancelPaymentUseCase({
    required PaymentRepository paymentRepo,
    required TransactionRunner transaction,
    DateTime Function() now = DateTime.now,
  }) : _paymentRepo = paymentRepo,
       _transaction = transaction,
       _now = now;

  final PaymentRepository _paymentRepo;
  final TransactionRunner _transaction;
  final DateTime Function() _now;

  /// Cancels a payment of today that did not settle a sale (a debt
  /// payment), in one unit of work: its amount goes back on the customer
  /// account. A sale's payments are cancelled with the sale.
  ///
  /// The cobro is cancelled whole (field-test-8 S7): the other payments of
  /// its operation ([Payment.operationId]) that did not settle a sale, are
  /// of today and still count are cancelled in the same unit of work; the
  /// sale's parts stay for the sale. A payment without an operation id
  /// cancels only itself.
  ///
  /// Cancelling a cancelled payment does nothing. Throws
  /// [ValidationFailure] when the payment cannot be cancelled and
  /// [NotFoundFailure] when it does not exist.
  Future<void> execute(String paymentId, {String? reason}) async {
    final note = cancellationReason(reason);
    final now = _now();
    await _transaction(() async {
      final payment = await _paymentRepo.findPayment(paymentId);
      if (payment == null) throw const NotFoundFailure('payment');
      if (payment.isCancelled) return;
      if (payment.saleId != null) {
        throw const ValidationFailure(
          'Este cobro se anula junto con su venta.',
        );
      }
      if (!isSameDay(payment.createdAt, now)) {
        throw const ValidationFailure(
          'Solo se pueden anular los cobros de hoy.',
        );
      }

      final operationId = payment.operationId;
      final operation = operationId == null
          ? [payment]
          : [
              payment,
              for (final other in await _paymentRepo.getOperationPayments(
                operationId,
              ))
                if (other.id != payment.id && other.isCancellableOn(now)) other,
            ];
      for (final part in operation) {
        await _paymentRepo.cancelPayment(part, at: now, reason: note);
      }
    });
  }

  /// Applies a cancellation the server already holds (the office or a
  /// previous push cancelled [paymentId] at [at]): its amount goes back on
  /// the customer account, whatever its day or sale, and nothing is queued.
  ///
  /// Returns false, changing nothing, when the payment is not on the device
  /// or is already cancelled.
  Future<bool> applyServerCancellation(
    String paymentId, {
    required DateTime at,
    String? reason,
  }) => _transaction(() async {
    final payment = await _paymentRepo.findPayment(paymentId);
    if (payment == null || payment.isCancelled) return false;
    await _paymentRepo.cancelPayment(
      payment,
      at: at,
      reason: reason,
      queue: false,
    );
    return true;
  });
}
