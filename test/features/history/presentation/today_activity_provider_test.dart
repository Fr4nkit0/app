import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/history/domain/models/day_activity.dart';
import 'package:app/features/history/presentation/providers/today_activity_provider.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';

/// S8: the Entregas summary names each container type as the catalog does,
/// its code without one, ordered by that name.
void main() {
  test('labels each type from the catalog and orders by label', () async {
    final container = ProviderContainer(
      overrides: [
        todayContainerMovementsProvider.overrideWith(
          (ref) => Stream.value(const [
            DayContainerFlow(code: 'B20', label: 'B20', delivered: 3),
            DayContainerFlow(code: 'NEW', label: 'NEW', returned: 1),
            DayContainerFlow(code: 'SIFON', label: 'SIFON', returned: 2),
          ]),
        ),
        containerTypesProvider.overrideWith(
          (ref) => Stream.value(const [
            ContainerType(id: 1, code: 'B20', label: 'Bidón 20L'),
            ContainerType(id: 2, code: 'SIFON', label: 'Agua con gas'),
          ]),
        ),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(todayContainerFlowsProvider, (_, _) {});
    addTearDown(sub.close);

    expect(sub.read(), isNull);
    await container.read(todayContainerMovementsProvider.future);
    await container.read(containerTypesProvider.future);

    expect(sub.read(), const [
      DayContainerFlow(code: 'SIFON', label: 'Agua con gas', returned: 2),
      DayContainerFlow(code: 'B20', label: 'Bidón 20L', delivered: 3),
      DayContainerFlow(code: 'NEW', label: 'NEW', returned: 1),
    ]);
  });
}
