import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/rentals/data/repositories/rental_prepayment.repository.dart';
import 'package:app/features/rentals/domain/rental_prepayment_rules.dart';

/// The driver cancels a rental prepayment (S6, #7, D9), only while none of
/// its periods was used; it is never edited. One not pushed yet simply
/// leaves the device with its queued insert; one the server holds is
/// marked cancelled and queued as a `rental_prepayment_cancellations`
/// record.
class CancelRentalPrepaymentUseCase {
  const CancelRentalPrepaymentUseCase({
    required RentalPrepaymentRepository repo,
    required TransactionRunner transaction,
    DateTime Function() now = DateTime.now,
  }) : _repo = repo,
       _transaction = transaction,
       _now = now;

  final RentalPrepaymentRepository _repo;
  final TransactionRunner _transaction;
  final DateTime Function() _now;

  /// Throws [NotFoundFailure] for an unknown prepayment and
  /// [ValidationFailure] when it is cancelled already, a period was used,
  /// or the [reason] is outside 3..500 characters.
  Future<void> execute(String id, {required String reason}) =>
      _transaction(() async {
        final prepayment = await _repo.find(id);
        if (prepayment == null) throw NotFoundFailure('rental prepayment $id');
        RentalPrepaymentRules.ensureCancellable(prepayment);
        final trimmed = RentalPrepaymentRules.validateReason(reason);
        if (!prepayment.pushed) {
          await _repo.deleteUnsent(id);
          return;
        }
        await _repo.cancel(id, at: _now(), reason: trimmed);
      });
}
