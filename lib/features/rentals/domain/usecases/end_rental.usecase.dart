import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/rentals/data/repositories/rental.repository.dart';
import 'package:app/features/rentals/domain/models/rental_end_reason.dart';

/// The driver ends a customer's rental subscription with a reason (S12,
/// S13). Returning the dispenser is a separate container movement.
class EndRentalUseCase {
  EndRentalUseCase(
    this._repo, {
    required TransactionRunner transaction,
    DateTime Function()? now,
  }) : _transaction = transaction,
       _now = now ?? DateTime.now;

  final RentalRepository _repo;
  final TransactionRunner _transaction;
  final DateTime Function() _now;

  /// Throws [ValidationFailure] when [reason] is [RentalEndReason.other]
  /// without [otherText].
  Future<void> execute({
    required String rentalId,
    required RentalEndReason reason,
    String? otherText,
  }) async {
    final text = reason.reasonText(otherText);
    if (text == null) {
      throw const ValidationFailure('Escribí el motivo de la baja.');
    }
    final at = _now();
    // The ending and its queue entry land together or not at all.
    await _transaction(() => _repo.endRental(rentalId, reason: text, at: at));
  }
}
