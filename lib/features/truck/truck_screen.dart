import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/widgets/motion/loading_skeleton.dart';
import 'package:app/core/widgets/screen_header.dart';
import 'package:app/core/widgets/section_title.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/products/presentation/providers/product_list_provider.dart';
import 'package:app/features/profile/providers/truck_rental_stock_provider.dart';
import 'package:app/features/profile/widgets/day_expenses_card.dart';
import 'package:app/features/profile/widgets/truck_load_card.dart';

/// The Camión tab: what is left on the truck and, behind the expenses flag,
/// the day expenses. The driver checks both several times a day.
class TruckScreen extends ConsumerWidget {
  const TruckScreen({super.key});

  /// Fake rows the loading skeleton draws in the shape of the truck load.
  static const _placeholderProducts = [
    Product(
      id: 'placeholder-1',
      name: 'Bidón 20 litros',
      unitLabel: 'u',
      price: 0,
    ),
    Product(
      id: 'placeholder-2',
      name: 'Sifón de soda',
      unitLabel: 'u',
      price: 0,
    ),
    Product(
      id: 'placeholder-3',
      name: 'Agua mineral',
      unitLabel: 'u',
      price: 0,
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final truckLoad = ref.watch(productListProvider);
    final truckSkeletons = ref.watch(truckSkeletonsProvider).value;
    final truckRentals = ref.watch(truckRentalStockProvider).value ?? const [];
    final expensesEnabled = ref.watch(driverExpensesEnabledProvider);
    final tokens = context.marilin;

    return Scaffold(
      backgroundColor: tokens.scaffoldMuted,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ScreenHeader(
              title: 'Camión',
              subtitle: 'Lo que llevás en la camioneta y tus gastos',
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                children: [
                  const SectionTitle('Carga en la camioneta'),
                  const SizedBox(height: 10),
                  switch (truckLoad) {
                    AsyncData(:final value) => TruckLoadCard(
                      products: value,
                      skeletons: truckSkeletons,
                      rentals: truckRentals,
                    ),
                    AsyncError() => Text(
                      'No se pudo leer la carga.',
                      style: tokens.subtitle.copyWith(fontSize: 13),
                    ),
                    _ => const LoadingSkeleton(
                      child: TruckLoadCard(products: _placeholderProducts),
                    ),
                  },
                  if (expensesEnabled) ...[
                    const SizedBox(height: 28),
                    const SectionTitle('Gastos'),
                    const SizedBox(height: 10),
                    const DayExpensesCardContainer(),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
