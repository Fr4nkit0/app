import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/features/history/domain/last_visit.dart';
import 'package:app/features/history/presentation/providers/history_repository_provider.dart';

/// How many of a customer's newest records the last visit is looked for
/// in: enough to hold the current stop's records and the visit before it.
const lastVisitRecordsWindow = 50;

/// The previous visit of [LastVisitQuery.customerId] stored on the device,
/// leaving out [LastVisitQuery.currentStopId] (the stop being visited) and
/// today's visits, like VISITA ANTERIOR (S13); null when there is none (S5).
final lastVisitProvider = StreamProvider.autoDispose
    .family<LastVisit?, LastVisitQuery>((ref, query) {
      // Only visits of an earlier day count (S13): today's, like the
      // original stop of a same-day reschedule, are this visit's day.
      final today = ref.watch(clockProvider)();
      return ref
          .watch(historyRepositoryProvider)
          .watchCustomerRecords(query.customerId, limit: lastVisitRecordsWindow)
          .map(
            (records) => lastVisitOf(
              records,
              currentStopId: query.currentStopId,
              beforeDay: today,
            ),
          );
    });

typedef LastVisitQuery = ({String customerId, String? currentStopId});
