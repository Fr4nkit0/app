import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/rentals/data/repositories/rental_prepayment.repository.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/rentals/domain/usecases/cancel_rental_prepayment.usecase.dart';
import 'package:app/features/rentals/domain/usecases/register_rental_prepayment.usecase.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';

/// Where rental prepayments are stored and queued (S6, #7).
final rentalPrepaymentRepositoryProvider = Provider<RentalPrepaymentRepository>(
  (ref) => DriftRentalPrepaymentRepository(ref.watch(databaseProvider)),
);

/// The prepayments of a rental, newest first, following every change.
final rentalPrepaymentsProvider = StreamProvider.autoDispose
    .family<List<RentalPrepayment>, String>(
      (ref, rentalId) => ref
          .watch(rentalPrepaymentRepositoryProvider)
          .watchForRental(rentalId),
    );

/// The prepayments recorded on a visit, keyed by its stop's id, for its
/// REGISTRO (field-test-8 S3). With RENTAL_PREPAYMENTS off there are none,
/// so the database is not read.
final visitRentalPrepaymentsProvider = StreamProvider.autoDispose
    .family<List<RentalPrepayment>, String>((ref, visitId) {
      if (!ref.watch(rentalPrepaymentsEnabledProvider)) {
        return Stream.value(const []);
      }
      return ref
          .watch(rentalPrepaymentRepositoryProvider)
          .watchForVisit(visitId);
    });

final registerRentalPrepaymentUseCaseProvider =
    Provider<RegisterRentalPrepaymentUseCase>(
      (ref) => RegisterRentalPrepaymentUseCase(
        repo: ref.watch(rentalPrepaymentRepositoryProvider),
        rentals: ref.watch(rentalRepositoryProvider),
        fees: ref.watch(rentalFeeResolverProvider),
        transaction: ref.watch(transactionRunnerProvider),
        enabled: ref.watch(rentalPrepaymentsEnabledProvider),
        now: ref.watch(clockProvider),
      ),
    );

final cancelRentalPrepaymentUseCaseProvider =
    Provider<CancelRentalPrepaymentUseCase>(
      (ref) => CancelRentalPrepaymentUseCase(
        repo: ref.watch(rentalPrepaymentRepositoryProvider),
        transaction: ref.watch(transactionRunnerProvider),
        now: ref.watch(clockProvider),
      ),
    );
