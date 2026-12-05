import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/features/history/domain/last_visit.dart';
import 'package:app/features/history/presentation/providers/history_repository_provider.dart';

/// How many of a customer's newest records the last visit is looked for
/// in: enough to hold the current stop's records and the visit before it.
const lastVisitRecordsWindow = 50;

/// The previous visit of [LastVisitQuery.customerId] stored on the device,
/// leaving out [LastVisitQuery.currentStopId] (the stop being visited);
/// null when there is none (S5).
final lastVisitProvider = StreamProvider.autoDispose
    .family<LastVisit?, LastVisitQuery>(
      (ref, query) => ref
          .watch(historyRepositoryProvider)
          .watchCustomerRecords(query.customerId, limit: lastVisitRecordsWindow)
          .map(
            (records) =>
                lastVisitOf(records, currentStopId: query.currentStopId),
          ),
    );

typedef LastVisitQuery = ({String customerId, String? currentStopId});
