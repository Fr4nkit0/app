import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/features/history/domain/previous_visit.dart';
import 'package:app/features/history/presentation/providers/history_repository_provider.dart';

/// How many of a customer's newest records the previous visit is looked
/// for in: enough to hold the current stop's records and the whole visit
/// before it.
const previousVisitRecordsWindow = 50;

/// The previous visit of [PreviousVisitQuery.customerId] stored on the
/// device, with what was recorded at it, leaving out
/// [PreviousVisitQuery.currentStopId] (the stop being visited); null when
/// there is none (S6).
final previousVisitProvider = StreamProvider.autoDispose
    .family<PreviousVisit?, PreviousVisitQuery>(
      (ref, query) => ref
          .watch(historyRepositoryProvider)
          .watchCustomerRecords(
            query.customerId,
            limit: previousVisitRecordsWindow,
          )
          .map(
            (records) =>
                previousVisitOf(records, currentStopId: query.currentStopId),
          ),
    );

typedef PreviousVisitQuery = ({String customerId, String? currentStopId});
