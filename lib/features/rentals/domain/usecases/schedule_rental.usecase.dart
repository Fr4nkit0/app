import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/rentals/data/repositories/rental.repository.dart';
import 'package:app/features/rentals/domain/rental_dates.dart';

/// The driver loads the charge day of an active rental that has none
/// ("Cargar día de cobro", S17 b). Locally the rental gets that day and its
/// next charge; the server charges a day of today or before right away.
class ScheduleRentalUseCase {
  ScheduleRentalUseCase(
    this._rentals, {
    required TransactionRunner transaction,
    DateTime Function()? now,
  }) : _transaction = transaction,
       _now = now ?? DateTime.now;

  final RentalRepository _rentals;
  final TransactionRunner _transaction;
  final DateTime Function() _now;

  /// Throws [NotFoundFailure] when the rental is not active and
  /// [ValidationFailure] when it already has a charge day.
  Future<void> execute({
    required String rentalId,
    required DateTime chargeOn,
  }) async {
    final day = dayString(chargeOn);
    await _transaction(
      () => _rentals.scheduleRental(
        rentalId,
        chargeOn: day,
        nextChargeOn: nextChargeFrom(day, _now()),
      ),
    );
  }
}
