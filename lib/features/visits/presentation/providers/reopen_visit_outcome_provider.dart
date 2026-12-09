import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/features/visits/domain/usecases/reopen_visit_outcome.usecase.dart';
import 'package:app/features/visits/presentation/providers/visit_repository_provider.dart';

/// The rule that turns a stop closed today as Ausente or Sin pedido into an
/// operation (S3, #11), shared by the sale, debt payment and container
/// return use cases.
final reopenVisitOutcomeProvider = Provider<ReopenVisitOutcome>(
  (ref) => ReopenVisitOutcome(
    visitRepo: ref.watch(visitRepositoryProvider),
    now: ref.watch(clockProvider),
  ),
);
