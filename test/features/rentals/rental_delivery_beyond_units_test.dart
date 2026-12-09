import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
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
  final debts = <int>[];

  @override
  Future<void> execute(
    Sale sale, {
    Payment? payment,
    List<ContainerMovement>? containerMovements,
    int debtAmount = 0,
  }) async {
    sales.add(sale);
    debts.add(debtAmount);
  }
}

class _RecordingRegisterDelivery implements RegisterRentalDeliveryUseCase {
  final deliveries = <RentalDelivery>[];

  @override
  Future<void> execute(
    RentalDelivery delivery, {
    List<ContainerMovement>? containerMovements,
  }) async {
    deliveries.add(delivery);
  }
}

/// S6 D5 (L14): a customer with an active rental who takes more included
/// bidones than they hold in favor gets them all as a rental delivery, the
/// units go below zero ("Debe N bidones") and nothing is charged; only
/// with RENTAL_PREPAYMENTS on.
void main() {
  const water = Product(
    id: 'water',
    name: 'Bidón 20L',
    unitLabel: '',
    price: 6500,
    containerType: 'BIDON_20L',
  );
  const soda = Product(id: 'soda', name: 'Soda 2L', unitLabel: '', price: 1000);

  group('SaleDraftState with rental products', () {
    test('an included product takes every unit, beyond the units in favor, '
        'and leaves them below zero', () {
      const draft = SaleDraftState(
        items: [SaleItem(product: water, quantity: 5)],
        unitsInFavor: {'water': 2},
        rentalProducts: {'water'},
      );
      expect(draft.lines.single.prepaidQuantity, 5);
      expect(draft.total, 0);
      expect(draft.isFullyPrepaid, isTrue);
      expect(draft.unitsInFavorAfter, {'water': -3});
    });

    test('without rental products the units in favor split the line as '
        'before', () {
      const draft = SaleDraftState(
        items: [SaleItem(product: water, quantity: 5)],
        unitsInFavor: {'water': 2},
      );
      expect(draft.lines.single.prepaidQuantity, 2);
      expect(draft.total, 3 * 6500);
      expect(draft.isFullyPrepaid, isFalse);
      expect(draft.unitsInFavorAfter, {'water': 0});
    });

    test('an included product with no units in favor still goes on the '
        'rental, and the driver can turn it off', () {
      const draft = SaleDraftState(
        items: [SaleItem(product: water, quantity: 2)],
        rentalProducts: {'water'},
      );
      expect(draft.hasUnitsInFavorToApply, isTrue);
      expect(draft.lines.single.prepaidQuantity, 2);
      expect(draft.unitsInFavorAfter, {'water': -2});

      final off = draft.copyWith(useUnitsInFavor: false);
      expect(off.lines.single.prepaidQuantity, 0);
      expect(off.total, 2 * 6500);
      expect(off.unitsInFavorAfter, isEmpty);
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

    ProviderContainer containerWith({
      required bool prepaymentsOn,
      Set<String> included = const {'water'},
    }) {
      final container = ProviderContainer(
        overrides: [
          rentalDeliveriesEnabledProvider.overrideWithValue(true),
          rentalPrepaymentsEnabledProvider.overrideWithValue(prepaymentsOn),
          registerSaleUseCaseProvider.overrideWithValue(sales),
          registerRentalDeliveryUseCaseProvider.overrideWithValue(deliveries),
          customerBalanceProvider.overrideWith((ref, id) => Stream.value(0)),
          customerUnitsInFavorProvider.overrideWith((ref, id) => units.stream),
          customerRentalIncludedProductsProvider.overrideWith(
            (ref, id) => Stream.value(included),
          ),
        ],
      );
      container.listen(saleDraftProvider, (_, _) {});
      addTearDown(container.dispose);
      return container;
    }

    Future<SaleDraft> sell(
      ProviderContainer container,
      Map<Product, int> quantities, {
      Map<String, int> inFavor = const {'water': 2},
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
        );
      for (final MapEntry(key: product, value: quantity)
          in quantities.entries) {
        notifier.setQuantity(SaleItem(product: product, quantity: 0), quantity);
      }
      units.add([
        for (final MapEntry(:key, :value) in inFavor.entries)
          UnitsInFavor(productId: key, productName: key, units: value),
      ]);
      await pumpEventQueue();
      return notifier;
    }

    test('flag on, 2 in favor and 5 taken: one rental delivery of 5, no '
        'sale and no payment', () async {
      final container = containerWith(prepaymentsOn: true);
      final notifier = await sell(container, {water: 5});

      expect(container.read(saleIsRentalDeliveryProvider), isTrue);
      expect(container.read(saleDraftProvider).unitsInFavorAfter, {
        'water': -3,
      });

      await notifier.commit();

      expect(sales.sales, isEmpty);
      final delivery = deliveries.deliveries.single;
      expect(delivery.customerId, 'c-1');
      expect(delivery.visitId, 'stop-1');
      expect(delivery.lines.single.productId, 'water');
      expect(delivery.lines.single.quantity, 5);
      expect(container.read(saleDraftProvider).isEmpty, isTrue);
    });

    test('flag off, 2 in favor and 5 taken: the sale charges the 3 left as '
        'before', () async {
      final container = containerWith(prepaymentsOn: false);
      final notifier = await sell(container, {water: 5});

      expect(container.read(saleIsRentalDeliveryProvider), isFalse);
      expect(container.read(saleDraftProvider).rentalProducts, isEmpty);

      notifier.setPaymentMethod(PaymentMethod.cash);
      await notifier.commit();

      expect(deliveries.deliveries, isEmpty);
      final sale = sales.sales.single;
      expect(sale.total, 3 * 6500);
      expect(sale.items.single.quantity, 5);
      expect(sale.items.single.prepaidQuantity, 2);
      expect(sale.paymentMethod, PaymentMethod.cash);
    });

    test(
      'flag on, a product not included in the rental keeps the split',
      () async {
        final container = containerWith(prepaymentsOn: true);
        final notifier = await sell(container, {soda: 5}, inFavor: {'soda': 2});

        expect(container.read(saleIsRentalDeliveryProvider), isFalse);

        notifier.setPaymentMethod(PaymentMethod.cash);
        await notifier.commit();

        expect(deliveries.deliveries, isEmpty);
        final sale = sales.sales.single;
        expect(sale.total, 3 * 1000);
        expect(sale.items.single.prepaidQuantity, 2);
      },
    );

    test(
      'flag on, a customer without an active rental keeps the split',
      () async {
        final container = containerWith(
          prepaymentsOn: true,
          included: const {},
        );
        final notifier = await sell(container, {water: 5});

        expect(container.read(saleIsRentalDeliveryProvider), isFalse);

        notifier.setPaymentMethod(PaymentMethod.cash);
        await notifier.commit();

        expect(deliveries.deliveries, isEmpty);
        final sale = sales.sales.single;
        expect(sale.total, 3 * 6500);
        expect(sale.items.single.prepaidQuantity, 2);
      },
    );

    test('flag on, a mixed cart puts every included unit on the rental and '
        'charges the rest', () async {
      final container = containerWith(prepaymentsOn: true);
      final notifier = await sell(container, {water: 5, soda: 2});

      expect(container.read(saleIsRentalDeliveryProvider), isFalse);

      notifier.setPaymentMethod(PaymentMethod.cash);
      await notifier.commit();

      expect(deliveries.deliveries, isEmpty);
      final sale = sales.sales.single;
      expect(sale.total, 2 * 1000);
      final byProduct = {for (final i in sale.items) i.product.id: i};
      expect(byProduct['water']!.quantity, 5);
      expect(byProduct['water']!.prepaidQuantity, 5);
      expect(byProduct['soda']!.quantity, 2);
      expect(byProduct['soda']!.prepaidQuantity, 0);
    });
  });

  group('DriftRentalRepository.watchIncludedProducts', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      for (final (id, name) in [('rental', 'Alquiler'), ('water', 'Bidón')]) {
        await db
            .into(db.productTable)
            .insert(
              ProductTableCompanion.insert(
                productId: drift.Value(id),
                name: name,
                price: 6500,
              ),
            );
      }
      await db
          .into(db.productInclusionTable)
          .insert(
            ProductInclusionTableCompanion.insert(
              productId: 'rental',
              includedProductId: 'water',
              quantity: 4,
            ),
          );
    });
    tearDown(() => db.close());

    Future<void> rent(String customerId, {bool enabled = true}) => db
        .into(db.customerRentalTable)
        .insert(
          CustomerRentalTableCompanion.insert(
            customerId: customerId,
            productId: 'rental',
            enabled: drift.Value(enabled),
          ),
        );

    test('the products the active rentals of the customer include', () async {
      await rent('c-1');
      await rent('c-2', enabled: false);
      final repository = DriftRentalRepository(db);

      expect(await repository.watchIncludedProducts('c-1').first, {'water'});
      expect(await repository.watchIncludedProducts('c-2').first, isEmpty);
      expect(await repository.watchIncludedProducts('c-3').first, isEmpty);
    });
  });
}
