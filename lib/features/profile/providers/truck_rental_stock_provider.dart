import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/domain/models/truck_containers.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/profile/models/truck_rental_stock.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';

/// The rentals available on today's truck, one per dispenser container
/// type lent by a rental product (field test 5, S16), counted with the same
/// [truckContainersProvider] the rental start checks (S12). Empty without a
/// route today or without rental products; a type without loads or
/// movements comes with `hasActivity` false and the card leaves it out.
final truckRentalStockProvider = FutureProvider<List<TruckRentalStock>>((
  ref,
) async {
  final offersFuture = ref.watch(rentalOffersProvider.future);
  final typesFuture = ref.watch(containerTypesProvider.future);
  final offers = await offersFuture;

  // Rental product names by the dispenser they lend, in catalog order.
  final namesByCode = <String, List<String>>{};
  final productIdsByCode = <String, Set<String>>{};
  for (final offer in offers) {
    final code = offer.containerType;
    // The skeletons already have their own row.
    if (code == null || code == ContainerType.skeletonCode) continue;
    namesByCode.putIfAbsent(code, () => []).add(offer.productName);
    productIdsByCode.putIfAbsent(code, () => {}).add(offer.productId);
  }
  if (namesByCode.isEmpty) return const [];

  final codes = namesByCode.keys.toList();
  final trucksFuture = [
    for (final code in codes) ref.watch(truckContainersProvider(code).future),
  ].wait;
  final (types, trucks) = await (typesFuture, trucksFuture).wait;
  final catalogLabels = {for (final t in types) t.code: t.label};

  return [
    for (final (i, code) in codes.indexed)
      if (trucks[i] case final TruckContainers truck)
        TruckRentalStock(
          containerType: code,
          label: _labelOf(code, catalogLabels[code], namesByCode[code]!),
          truck: truck,
          productIds: productIdsByCode[code]!,
        ),
  ];
});

/// The catalog label when it says more than the code (the description, as
/// no non-rental product uses a dispenser); else the only rental product's
/// name; else the code.
String _labelOf(String code, String? catalogLabel, List<String> rentalNames) {
  if (catalogLabel != null && catalogLabel != code) return catalogLabel;
  if (rentalNames.length == 1) return rentalNames.single;
  return code;
}
