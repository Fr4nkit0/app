import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/features/history/data/repositories/day_activity.repository.dart';
import 'package:app/features/history/domain/models/day_activity.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';

final dayActivityRepositoryProvider = Provider<DayActivityRepository>(
  (ref) => DayActivityRepository(ref.watch(databaseProvider)),
);

/// Today's sales that are not cancelled (S8), for the Ventas filter.
final todaySalesProvider = StreamProvider.autoDispose<DaySales>(
  (ref) => ref
      .watch(dayActivityRepositoryProvider)
      .watchSales(ref.watch(clockProvider)()),
);

/// Today's visits, with and without a sale (S8), for the Visitas filter.
final todayVisitsProvider = StreamProvider.autoDispose<DayVisits>(
  (ref) => ref
      .watch(dayActivityRepositoryProvider)
      .watchVisits(ref.watch(clockProvider)()),
);

/// Today's container movements per type as stored, labelled with their
/// code.
final todayContainerMovementsProvider =
    StreamProvider.autoDispose<List<DayContainerFlow>>(
      (ref) => ref
          .watch(dayActivityRepositoryProvider)
          .watchContainerFlows(ref.watch(clockProvider)()),
    );

/// Today's containers delivered and returned per type (S8), for the
/// Entregas filter, labelled as the catalog names each type (its code
/// while the catalog is read or without the type) and ordered by label.
/// Null until the movements were read.
final todayContainerFlowsProvider =
    Provider.autoDispose<List<DayContainerFlow>?>((ref) {
      // Both are watched before either is checked, so the catalog is read
      // alongside the movements.
      final types = ref.watch(containerTypesProvider).value ?? const [];
      final flows = ref.watch(todayContainerMovementsProvider).value;
      if (flows == null) return null;
      final labels = {for (final type in types) type.code: type.label};
      return [
        for (final flow in flows)
          flow.withLabel(labels[flow.code] ?? flow.code),
      ]..sort((a, b) => a.label.compareTo(b.label));
    });
