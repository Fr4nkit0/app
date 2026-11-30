import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/rentals/domain/models/rental_delivery.dart';
import 'package:app/features/rentals/domain/models/units_in_favor.dart';
import 'package:app/features/rentals/domain/usecases/register_rental_delivery.usecase.dart';
import 'package:app/features/rentals/presentation/providers/rental_delivery_providers.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/domain/models/sale_draft_state.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';
import 'package:app/features/sales/presentation/providers/register_sale_usecase_provider.dart';
import 'package:app/features/sales/presentation/providers/sale_draft_provider.dart';

class _RecordingRegisterSale implements RegisterSaleUseCase {
  final sales = <Sale>[];

  @override
  Future<void> execute(
    Sale sale, {
    Payment? payment,
    List<ContainerMovement>? containerMovements,
    int debtAmount = 0,
  }) async {
    sales.add(sale);
  }
}

class _RecordingRegisterDelivery implements RegisterRentalDeliveryUseCase {
  final deliveries = <RentalDelivery>[];
  final movements = <List<ContainerMovement>?>[];

  @override
  Future<void> execute(
    RentalDelivery delivery, {
    List<ContainerMovement>? containerMovements,
  }) async {
    deliveries.add(delivery);
    movements.add(containerMovements);
  }
}

/// A draft fully paid with units in favor becomes a rental delivery (S1).
void main() {
  const water = Product(
    id: 'water',
    name: 'Bidón 20L',
    unitLabel: '',
    price: 6500,
    containerType: 'BIDON_20L',
  );

  group('SaleDraftState.isFullyPrepaid', () {
    SaleDraftState draft(int units, {bool use = true}) => SaleDraftState(
      items: const [SaleItem(product: water, quantity: 3)],
      unitsInFavor: {'water': units},
      useUnitsInFavor: use,
    );

    test('every unit from the units in favor', () {
      expect(draft(3).isFullyPrepaid, isTrue);
      expect(draft(5).isFullyPrepaid, isTrue);
    });

    test('some units charged, units turned off or no lines', () {
      expect(draft(2).isFullyPrepaid, isFalse);
      expect(draft(3, use: false).isFullyPrepaid, isFalse);
      expect(const SaleDraftState().isFullyPrepaid, isFalse);
    });
  });

  group('SaleDraft.commit', () {
    late _RecordingRegisterSale sales;
    late _RecordingRegisterDelivery deliveries;
    late StreamController<List<UnitsInFavor>> units;

    setUp(() {
      sales = _RecordingRegisterSale();
      deliveries = _RecordingRegisterDelivery();
      units = StreamController<List<UnitsInFavor>>.broadcast();
    });
    tearDown(() => units.close());

    ProviderContainer containerWith({required bool deliveriesOn}) {
      final container = ProviderContainer(
        overrides: [
          rentalSubscriptionEnabledProvider.overrideWithValue(true),
          rentalDeliveriesEnabledProvider.overrideWithValue(deliveriesOn),
          registerSaleUseCaseProvider.overrideWithValue(sales),
          registerRentalDeliveryUseCaseProvider.overrideWithValue(deliveries),
          customerBalanceProvider.overrideWith((ref, id) => Stream.value(0)),
          customerUnitsInFavorProvider.overrideWith((ref, id) => units.stream),
        ],
      );
      container.listen(saleDraftProvider, (_, _) {});
      addTearDown(container.dispose);
      return container;
    }

    Future<SaleDraft> sell(
      ProviderContainer container, {
      required int unitsInFavor,
    }) async {
      final notifier = container.read(saleDraftProvider.notifier)
        ..selectCustomer(
          Customer(
            id: 'c-1',
            name: 'Kiosco',
            addresses: const [],
            preferences: const [],
          ),
          visitId: 'stop-1',
        )
        ..setQuantity(const SaleItem(product: water, quantity: 0), 3);
      units.add([
        UnitsInFavor(
          productId: 'water',
          productName: 'Bidón 20L',
          units: unitsInFavor,
        ),
      ]);
      await pumpEventQueue();
      return notifier;
    }

    test('flag on and every unit prepaid: a rental delivery, no sale, and '
        'no payment method needed', () async {
      final container = containerWith(deliveriesOn: true);
      final notifier = await sell(container, unitsInFavor: 4);
      expect(container.read(saleIsRentalDeliveryProvider), isTrue);

      await notifier.commit();

      expect(sales.sales, isEmpty);
      final delivery = deliveries.deliveries.single;
      expect(delivery.customerId, 'c-1');
      expect(delivery.visitId, 'stop-1');
      expect(delivery.lines.single.productId, 'water');
      expect(delivery.lines.single.quantity, 3);
      final movement = deliveries.movements.single!.single;
      expect(movement.containerType, 'BIDON_20L');
      expect(movement.deliveredQuantity, 3);
      expect(movement.visitId, 'stop-1');
      // The draft starts over, like after a sale.
      expect(container.read(saleDraftProvider).isEmpty, isTrue);
    });

    test('flag on and some units charged: still a sale', () async {
      final container = containerWith(deliveriesOn: true);
      final notifier = await sell(container, unitsInFavor: 2);
      expect(container.read(saleIsRentalDeliveryProvider), isFalse);

      notifier.setPaymentMethod(PaymentMethod.cash);
      await notifier.commit();

      expect(deliveries.deliveries, isEmpty);
      final sale = sales.sales.single;
      expect(sale.total, 6500);
      expect(sale.items.single.prepaidQuantity, 2);
    });

    test('flag off and every unit prepaid: the \$0 sale as before', () async {
      final container = containerWith(deliveriesOn: false);
      final notifier = await sell(container, unitsInFavor: 4);
      expect(container.read(saleIsRentalDeliveryProvider), isFalse);

      // Without a method nothing is saved, as before.
      await notifier.commit();
      expect(sales.sales, isEmpty);

      notifier.setPaymentMethod(PaymentMethod.cash);
      await notifier.commit();

      expect(deliveries.deliveries, isEmpty);
      final sale = sales.sales.single;
      expect(sale.total, 0);
      expect(sale.paymentMethod, PaymentMethod.cash);
      expect(sale.items.single.quantity, 3);
      expect(sale.items.single.prepaidQuantity, 3);
    });
  });
}
