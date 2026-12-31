import 'package:uuid/uuid.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/payments/domain/transfer_date.dart';
import 'package:app/features/rentals/data/repositories/rental.repository.dart';
import 'package:app/features/rentals/data/repositories/rental_prepayment.repository.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/rentals/domain/rental_fee.dart';
import 'package:app/features/rentals/domain/rental_prepayment_rules.dart';

String _uuidV4() => const Uuid().v4();

/// The customer pays whole periods of their rental ahead (S6, #7): stored
/// with a new uuid at the rental's current fee (locked, D3) and queued as a
/// `rental_prepayments` record in one unit of work. The customer's balance
/// is not touched (D1).
///
/// The current fee is the one [RentalFeeResolver] prices for today (field
/// test 7, S3), the same the server checks the amount against; without
/// [fees] it is the stored fee.
class RegisterRentalPrepaymentUseCase {
  const RegisterRentalPrepaymentUseCase({
    required RentalPrepaymentRepository repo,
    required RentalRepository rentals,
    RentalFeeResolver? fees,
    required TransactionRunner transaction,
    required bool enabled,
    DateTime Function() now = DateTime.now,
    String Function() newId = _uuidV4,
  }) : _repo = repo,
       _rentals = rentals,
       _fees = fees,
       _transaction = transaction,
       _enabled = enabled,
       _now = now,
       _newId = newId;

  final RentalPrepaymentRepository _repo;
  final RentalRepository _rentals;
  final RentalFeeResolver? _fees;
  final TransactionRunner _transaction;

  /// The `rentalPrepaymentsEnabled` flag: off, nothing is stored or queued.
  final bool _enabled;
  final DateTime Function() _now;
  final String Function() _newId;

  /// Prepays [periods] of the rental [rentalId] by [method], made in
  /// [visitId] when given. [amount], when given (what the driver saw),
  /// must be [periods] × the current fee. A [transferDate] is kept only on
  /// a transfer or a mixed one. A mixed one (field test 8, S4) stores its
  /// [cashAmount] and [transferAmount], both above 0 and adding up to the
  /// total; a single method ignores them.
  ///
  /// Throws [ValidationFailure] with the flag off, [periods] outside
  /// 1..12, a rental not active or without a charge day, an unknown fee, a
  /// mismatching [amount], mixed parts missing or not adding up, or a
  /// transfer date breaking [TransferDate].
  Future<RentalPrepayment> execute({
    required String rentalId,
    required int periods,
    required RentalPrepaymentMethod method,
    int? amount,
    int? cashAmount,
    int? transferAmount,
    DateTime? transferDate,
    String? visitId,
  }) async {
    if (!_enabled) {
      throw const ValidationFailure(RentalPrepaymentRules.disabled);
    }
    RentalPrepaymentRules.validatePeriods(periods);
    final mixed = method == RentalPrepaymentMethod.mixed;
    if (mixed) {
      RentalPrepaymentRules.validateMixedParts(
        cashAmount: cashAmount,
        transferAmount: transferAmount,
      );
    }
    final now = _now();
    final day = method == RentalPrepaymentMethod.cash ? null : transferDate;
    if (day != null) {
      final problem = TransferDate.problem(day, paidAt: now);
      if (problem != null) throw ValidationFailure(problem);
    }
    return _transaction(() async {
      final stored = RentalPrepaymentRules.ensureChargeable(
        await _rentals.findRental(rentalId),
      );
      final rental = await _fees?.current(stored) ?? stored;
      final fee = RentalPrepaymentRules.periodFeeOf(rental);
      if (fee == null) {
        throw const ValidationFailure(RentalPrepaymentRules.unknownFee);
      }
      if (amount != null) {
        RentalPrepaymentRules.validateAmount(
          amount: amount,
          periods: periods,
          periodFee: fee,
        );
      }
      final total = RentalPrepaymentRules.amountFor(periods, fee);
      if (mixed) {
        RentalPrepaymentRules.validateMixedSum(
          cashAmount: cashAmount!,
          transferAmount: transferAmount!,
          amount: total,
        );
      }
      final prepayment = RentalPrepayment(
        id: _newId(),
        rentalId: rental.id,
        customerId: rental.customerId,
        periods: periods,
        periodFee: fee,
        amount: total,
        method: method,
        cashAmount: mixed ? cashAmount : null,
        transferAmount: mixed ? transferAmount : null,
        transferDate: day == null ? null : TransferDate.dayOf(day),
        visitId: visitId,
        recordedAt: now,
        status: RentalPrepaymentStatus.active,
      );
      await _repo.insert(prepayment);
      return prepayment;
    });
  }
}
