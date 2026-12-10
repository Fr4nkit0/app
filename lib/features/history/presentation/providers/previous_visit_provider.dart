import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/features/history/domain/previous_visit.dart';
import 'package:app/features/history/presentation/providers/history_repository_provider.dart';

/// How many of a customer's newest records the previous visit is looked
/// for in: enough to hold the current stop's records and the whole visit
/// before it.
const previousVisitRecordsWindow = 50;

/// The previous visit of [PreviousVisitQuery.customerId] stored on the
/// device, with what was recorded at it, leaving out
/// [PreviousVisitQuery.currentStopId] (the stop being visited) and today's
/// visits: the newest visit of an earlier day (S13); null when there is
/// none (S6).
final previousVisitProvider = StreamProvider.autoDispose
    .family<PreviousVisit?, PreviousVisitQuery>((ref, query) {
      // Only visits of an earlier day count (S13): today's, like the
      // original stop of a same-day reschedule, are this visit's day.
      final today = ref.watch(clockProvider)();
      return ref
          .watch(historyRepositoryProvider)
          .watchCustomerRecords(
            query.customerId,
            limit: previousVisitRecordsWindow,
          )
          .map(
            (records) => previousVisitOf(
              records,
              currentStopId: query.currentStopId,
              beforeDay: today,
            ),
          );
    });

typedef PreviousVisitQuery = ({String customerId, String? currentStopId});
